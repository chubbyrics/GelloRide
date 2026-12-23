-- Admins see masked emails and phone numbers. Only an admin with can_reveal can switch to full details.
ALTER TABLE users ADD COLUMN IF NOT EXISTS can_reveal boolean NOT NULL DEFAULT false;
