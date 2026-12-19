-- Weapon state for a gun a character holds with no inventory item behind it (admin-given, legacy save,
-- anything calling GiveWeaponToPed directly): condition, magazine and chamber live in this JSON blob on the
-- same bs_character_weapons row (006_weapons.sql) until a real weapon item exists. Additive only.

ALTER TABLE `bs_character_weapons`
    ADD COLUMN IF NOT EXISTS `meta` LONGTEXT NULL AFTER `ammo`;
