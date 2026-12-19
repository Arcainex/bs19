-- bs_skills: a perk whose parkour move is switched off is kept but set inactive, with the points that were paid
-- back for it. inactive_reason NULL = active. refunded_points is the one-time refund marker: a perk is only paid
-- back while it goes from active to inactive, and the same points are taken again when it is reactivated.
ALTER TABLE `bs_character_perks` ADD COLUMN IF NOT EXISTS `inactive_reason` VARCHAR(32) NULL DEFAULT NULL;
ALTER TABLE `bs_character_perks` ADD COLUMN IF NOT EXISTS `refunded_points` INT UNSIGNED NOT NULL DEFAULT 0;
ALTER TABLE `bs_character_perks` ADD COLUMN IF NOT EXISTS `inactive_at` TIMESTAMP NULL DEFAULT NULL;
