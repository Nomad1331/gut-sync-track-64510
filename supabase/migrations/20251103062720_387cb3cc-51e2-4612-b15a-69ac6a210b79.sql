-- Create secure function for creating referrals
CREATE OR REPLACE FUNCTION public.create_referral(
  referrer_code text,
  referred_user_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  referrer_user_id UUID;
BEGIN
  -- Get referrer ID from referral code
  SELECT id INTO referrer_user_id
  FROM profiles
  WHERE referral_code = lower(trim(referrer_code));
  
  IF referrer_user_id IS NULL THEN
    RAISE EXCEPTION 'Invalid referral code';
  END IF;
  
  IF referrer_user_id = referred_user_id THEN
    RAISE EXCEPTION 'Cannot refer yourself';
  END IF;
  
  -- Insert referral record
  INSERT INTO referrals (referrer_id, referred_id, completed)
  VALUES (referrer_user_id, referred_user_id, false)
  ON CONFLICT DO NOTHING;
  
  -- Update referred user's profile
  UPDATE profiles
  SET referred_by = referrer_code
  WHERE id = referred_user_id;
END;
$$;