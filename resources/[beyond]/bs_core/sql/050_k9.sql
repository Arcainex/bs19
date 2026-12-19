-- bs_k9: one dog per character. status is 'alive' or 'dead'; a dead dog's row stays so the re-adopt cooldown
-- (died_at + K9.Adopt.deathCooldown) survives a restart, and adopting again overwrites it. is_out = the dog was
-- with its owner at the last save, so it comes back on the next spawn. bs_k9 also creates this table itself.

CREATE TABLE IF NOT EXISTS `bs_k9_dogs` (
    `character_id` INT UNSIGNED NOT NULL,
    `name`         VARCHAR(32) NOT NULL,
    `model`        VARCHAR(32) NOT NULL,
    `health`       SMALLINT UNSIGNED NOT NULL DEFAULT 300,
    `status`       VARCHAR(8) NOT NULL DEFAULT 'alive',
    `is_out`       TINYINT(1) NOT NULL DEFAULT 0,
    `died_at`      INT UNSIGNED NULL DEFAULT NULL,
    `adopted_at`   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at`   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`character_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
