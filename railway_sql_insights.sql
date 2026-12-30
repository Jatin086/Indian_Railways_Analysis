-- =============================================
-- INDIAN RAILWAYS DELAY ANALYSIS (MySQL 8.0+)
-- =============================================

-- 1. SELECT DATABASE
USE railway;
SHOW TABLES;

-- 2. EXPLORE
DESCRIBE trips;
DESCRIBE stoppages;
SELECT * FROM trips LIMIT 10;
SELECT * FROM stoppages LIMIT 10;

-- 3. VALIDATE THE LOAD
SELECT 'trips' AS table_name, COUNT(*) AS total_rows FROM trips
UNION ALL SELECT 'stoppages', COUNT(*) FROM stoppages
UNION ALL SELECT 'live_station', COUNT(*) FROM live_station
UNION ALL SELECT 'seat_search', COUNT(*) FROM seat_search
UNION ALL SELECT 'seat_availability', COUNT(*) FROM seat_availability;

-- Duplicate trips (expect no rows)
SELECT train_number, journey_date, COUNT(*) AS copies
FROM trips
GROUP BY train_number, journey_date
HAVING COUNT(*) > 1;

-- Stops with no delay data
SELECT COUNT(*) AS missing_delay
FROM stoppages
WHERE has_delay_data = 0;

-- 4. OVERALL KPIs
SELECT COUNT(*) AS trips,
       COUNT(DISTINCT train_number) AS trains,
       ROUND(AVG(final_arrival_delay_mins), 1) AS avg_delay,
       ROUND(100 * AVG(delay_category_label = 'On-Time'), 1) AS on_time_pct,
       ROUND(100 * AVG(is_major_delay), 1) AS major_delay_pct
FROM trips;

-- 5. DELAY CATEGORIES
SELECT delay_category_label, COUNT(*) AS trips,
       MIN(final_arrival_delay_mins) AS min_delay,
       MAX(final_arrival_delay_mins) AS max_delay
FROM trips
GROUP BY delay_category_label;

-- 6. TOP 10 DELAYED TRAINS
SELECT train_number, COUNT(*) AS trips,
       ROUND(AVG(final_arrival_delay_mins), 1) AS avg_delay
FROM trips
GROUP BY train_number
HAVING COUNT(*) >= 10
ORDER BY avg_delay DESC
LIMIT 10;

-- 7. TOP 10 DELAYED STATIONS
SELECT station_name, COUNT(*) AS visits,
       ROUND(AVG(arrival_delay_mins), 1) AS avg_delay
FROM stoppages
WHERE has_delay_data = 1
GROUP BY station_name
HAVING COUNT(*) >= 100
ORDER BY avg_delay DESC
LIMIT 10;

-- 8. WHERE DELAY BUILDS UP (CTE + LAG)
WITH steps AS (
  SELECT station_name,
         arrival_delay_mins - LAG(departure_delay_mins) OVER (
           PARTITION BY train_number, journey_date ORDER BY stop_seq
         ) AS delay_added
  FROM stoppages
  WHERE has_delay_data = 1
)
SELECT station_name, ROUND(AVG(delay_added), 1) AS avg_delay_added
FROM steps
WHERE delay_added IS NOT NULL
GROUP BY station_name
HAVING COUNT(*) >= 100
ORDER BY avg_delay_added DESC
LIMIT 10;

-- 9. WEEKDAY VS WEEKEND
SELECT IF(is_weekend = 1, 'Weekend', 'Weekday') AS day_type,
       COUNT(*) AS trips,
       ROUND(AVG(final_arrival_delay_mins), 1) AS avg_delay
FROM trips
GROUP BY day_type;

-- 10. RANK TRAINS BY DISTANCE BAND (RANK)
WITH train_avg AS (
  SELECT train_number,
         CASE WHEN MAX(total_distance_km) < 500 THEN 'Short'
              WHEN MAX(total_distance_km) < 1500 THEN 'Medium'
              ELSE 'Long' END AS band,
         AVG(final_arrival_delay_mins) AS avg_delay
  FROM trips
  GROUP BY train_number
),
ranked AS (
  SELECT *, RANK() OVER (PARTITION BY band ORDER BY avg_delay DESC) AS rnk
  FROM train_avg
)
SELECT band, train_number, ROUND(avg_delay, 1) AS avg_delay
FROM ranked
WHERE rnk <= 5
ORDER BY band, rnk;

-- 11. SEAT AVAILABILITY (JOIN)
SELECT s.travel_class, s.quota,
       ROUND(AVG(a.prediction_pct), 1) AS avg_confirm_chance,
       ROUND(100 * AVG(a.can_book), 1) AS bookable_pct
FROM seat_search s
JOIN seat_availability a ON s.search_id = a.search_id
GROUP BY s.travel_class, s.quota
ORDER BY s.travel_class, s.quota;

-- 12. VIEW FOR POWER BI
CREATE OR REPLACE VIEW dim_train AS
SELECT train_number,
       MAX(total_distance_km) AS distance_km,
       MAX(num_stoppages) AS stoppages
FROM trips
GROUP BY train_number;

SELECT * FROM dim_train LIMIT 10;