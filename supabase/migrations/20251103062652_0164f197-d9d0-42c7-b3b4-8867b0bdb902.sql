-- Lock down referrals table - prevent direct client modifications
DROP POLICY IF EXISTS "System can insert referrals" ON referrals;
DROP POLICY IF EXISTS "System can update referrals" ON referrals;

CREATE POLICY "Block direct referral inserts" ON referrals
FOR INSERT 
TO authenticated
WITH CHECK (false);

CREATE POLICY "Block direct referral updates" ON referrals
FOR UPDATE
TO authenticated
USING (false);

-- Add username validation constraints
ALTER TABLE profiles 
ADD CONSTRAINT username_length_check 
CHECK (length(trim(username)) >= 3 AND length(username) <= 20);

ALTER TABLE profiles
ADD CONSTRAINT username_not_empty
CHECK (trim(username) != '');

ALTER TABLE profiles
ADD CONSTRAINT referral_code_valid
CHECK (referral_code IS NULL OR (referral_code ~ '^[a-z0-9]+$' AND length(referral_code) >= 3));

-- Add notes length validation
ALTER TABLE logs
ADD CONSTRAINT notes_length_check
CHECK (notes IS NULL OR length(notes) <= 500);