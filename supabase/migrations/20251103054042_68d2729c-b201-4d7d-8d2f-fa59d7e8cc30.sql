-- Create app role enum if it doesn't exist
DO $$ BEGIN
  CREATE TYPE public.app_role AS ENUM ('admin', 'moderator', 'user');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

-- Function to check user roles (prevents RLS recursion)
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role app_role)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = _user_id
      AND role = _role
  )
$$;

-- Function to handle new user creation
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, username)
  VALUES (
    NEW.id,
    COALESCE(
      NEW.raw_user_meta_data->>'username',
      'User' || substring(NEW.id::text FROM 1 FOR 8)
    )
  );
  
  -- Give all new users the 'user' role by default
  INSERT INTO public.user_roles (user_id, role)
  VALUES (NEW.id, 'user');
  
  RETURN NEW;
END;
$$;

-- Function to handle updated_at timestamps
CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at = timezone('utc'::text, now());
  RETURN NEW;
END;
$$;

-- Function to get leaderboard data
CREATE OR REPLACE FUNCTION public.get_leaderboard()
RETURNS TABLE(username text, user_id uuid, log_count bigint, rank bigint)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = 'public'
AS $$
  SELECT 
    p.username,
    p.id as user_id,
    COUNT(l.id) as log_count,
    ROW_NUMBER() OVER (ORDER BY COUNT(l.id) DESC) as rank
  FROM profiles p
  LEFT JOIN logs l ON l.user_id = p.id
  GROUP BY p.id, p.username
  HAVING COUNT(l.id) > 0
  ORDER BY log_count DESC
$$;

-- Function to get referral stats
CREATE OR REPLACE FUNCTION public.get_referral_stats(user_uuid uuid)
RETURNS TABLE(
  total_referrals bigint,
  completed_referrals bigint,
  next_badge_name text,
  next_badge_icon text,
  next_badge_threshold integer,
  progress_to_next integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
AS $$
DECLARE
  total_refs BIGINT;
  completed_refs BIGINT;
  next_badge RECORD;
BEGIN
  -- Get total and completed referrals
  SELECT COUNT(*), COUNT(*) FILTER (WHERE completed = true)
  INTO total_refs, completed_refs
  FROM referrals
  WHERE referrer_id = user_uuid;
  
  -- Get next badge to earn
  SELECT b.name, b.icon, b.referral_threshold
  INTO next_badge
  FROM badges b
  WHERE b.referral_threshold > completed_refs
  AND NOT EXISTS (
    SELECT 1 FROM user_badges ub 
    WHERE ub.user_id = user_uuid AND ub.badge_id = b.id
  )
  ORDER BY b.referral_threshold ASC
  LIMIT 1;
  
  RETURN QUERY SELECT 
    total_refs,
    completed_refs,
    next_badge.name,
    next_badge.icon,
    next_badge.referral_threshold,
    completed_refs::INTEGER;
END;
$$;

-- Function to complete a referral
CREATE OR REPLACE FUNCTION public.complete_referral(referred_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
AS $$
DECLARE
  referrer_user_id UUID;
  completed_count INTEGER;
  badge_record RECORD;
BEGIN
  -- Update referral to completed
  UPDATE referrals 
  SET completed = true 
  WHERE referred_id = referred_user_id
  RETURNING referrer_id INTO referrer_user_id;
  
  IF referrer_user_id IS NULL THEN
    RETURN;
  END IF;
  
  -- Get completed referral count
  SELECT COUNT(*) INTO completed_count
  FROM referrals
  WHERE referrer_id = referrer_user_id AND completed = true;
  
  -- Award badges based on threshold
  FOR badge_record IN 
    SELECT id FROM badges 
    WHERE referral_threshold <= completed_count
  LOOP
    INSERT INTO user_badges (user_id, badge_id)
    VALUES (referrer_user_id, badge_record.id)
    ON CONFLICT (user_id, badge_id) DO NOTHING;
  END LOOP;
END;
$$;