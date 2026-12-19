-- Custom stats for vehicles (bs_core stats API), keyed by plate like bs_vehicles.
CREATE TABLE IF NOT EXISTS `bs_vehicle_stats` (
    `plate`      VARCHAR(12) NOT NULL,
    `stats`      LONGTEXT NOT NULL,
    `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`plate`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
