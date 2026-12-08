-- =====================================================
-- PHASE 2, STEP 1: Profile the raw data
-- =====================================================


-- Query 1: Count missing values in important columns
-- -----------------------------------------------------

SELECT
    SUM(booking_id     IS NULL OR TRIM(booking_id)     = '') AS missing_booking_id,
    SUM(passenger_id   IS NULL OR TRIM(passenger_id)   = '') AS missing_passenger_id,
    SUM(fare_amount    IS NULL OR TRIM(fare_amount)    = '') AS missing_fare,
    SUM(booking_status IS NULL OR TRIM(booking_status) = '') AS missing_status
FROM bookings_raw;



-- Query 2: Count duplicate booking IDs
-- -----------------------------------------------------

SELECT COUNT(*) AS duplicated_ids
FROM (
    SELECT booking_id
    FROM bookings_raw
    WHERE TRIM(booking_id) <> ''
    GROUP BY booking_id
    HAVING COUNT(*) > 1
) AS t;     -- a subquery in FROM must have an alias, here "t"



-- Query 3: Find inconsistent text spellings
-- -----------------------------------------------------

SELECT fare_class COLLATE utf8mb4_bin AS fare_class,
       COUNT(*) AS n
FROM bookings_raw
GROUP BY fare_class COLLATE utf8mb4_bin
ORDER BY n DESC;



-- Query 4: Find which date formats are used
-- -----------------------------------------------------

SELECT
    CASE
        WHEN booking_date REGEXP '^[0-9]{4}-'         THEN 'YYYY-MM-DD'
        WHEN booking_date REGEXP '^[0-9]{2}/'         THEN 'DD/MM/YYYY'
        WHEN booking_date REGEXP '^[0-9]{2}-[A-Za-z]' THEN 'DD-Mon-YYYY'
        ELSE 'blank/other'
    END AS date_format,
    COUNT(*) AS n
FROM bookings_raw
GROUP BY date_format;



-- Query 5: Find which fare formats are used
-- -----------------------------------------------------

SELECT
    CASE
        WHEN fare_amount REGEXP '^[0-9]+$'          THEN 'plain number'
        WHEN fare_amount REGEXP '^[0-9,]+$'         THEN 'has commas'
        WHEN fare_amount LIKE 'Rs%'                 THEN 'Rs prefix'
        WHEN fare_amount REGEXP '^[0-9]+\\.[0-9]+$' THEN 'has decimals'
        ELSE 'blank/other'
    END AS fare_format,
    COUNT(*) AS n
FROM bookings_raw
GROUP BY fare_format;

-- =====================================================
-- Step 2: Build bookings_clean
-- =====================================================

USE airline_project;

DROP TABLE IF EXISTS bookings_clean;

CREATE TABLE bookings_clean AS
WITH valid_rows AS (
  
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY booking_id ORDER BY booking_id) AS rn
    FROM bookings_raw
    WHERE booking_id     IS NOT NULL AND TRIM(booking_id)     <> ''
      AND passenger_id   IS NOT NULL AND TRIM(passenger_id)   <> ''
      AND fare_amount    IS NOT NULL AND TRIM(fare_amount)    <> ''
      AND booking_status IS NOT NULL AND TRIM(booking_status) <> ''
)
SELECT
    TRIM(booking_id)   AS booking_id,
    TRIM(passenger_id) AS passenger_id,
    TRIM(passenger_name) AS passenger_name,
    TRIM(flight_number)  AS flight_number,

    -- Airport codes: remove stray spaces and force uppercase
    UPPER(TRIM(origin))      AS origin,
    UPPER(TRIM(destination)) AS destination,

    -- Dates: each format needs its own pattern in STR_TO_DATE
    -- (%Y = 4-digit year, %m = month number, %d = day, %b = short month name)
    CASE
        WHEN TRIM(booking_date) REGEXP '^[0-9]{4}-'         THEN STR_TO_DATE(TRIM(booking_date), '%Y-%m-%d')
        WHEN TRIM(booking_date) REGEXP '^[0-9]{2}/'         THEN STR_TO_DATE(TRIM(booking_date), '%d/%m/%Y')
        WHEN TRIM(booking_date) REGEXP '^[0-9]{2}-[A-Za-z]' THEN STR_TO_DATE(TRIM(booking_date), '%d-%b-%Y')
    END AS booking_date,

    CASE
        WHEN TRIM(travel_date) REGEXP '^[0-9]{4}-'         THEN STR_TO_DATE(TRIM(travel_date), '%Y-%m-%d')
        WHEN TRIM(travel_date) REGEXP '^[0-9]{2}/'         THEN STR_TO_DATE(TRIM(travel_date), '%d/%m/%Y')
        WHEN TRIM(travel_date) REGEXP '^[0-9]{2}-[A-Za-z]' THEN STR_TO_DATE(TRIM(travel_date), '%d-%b-%Y')
    END AS travel_date,

    -- Text columns: match on LOWER(TRIM(...)) so every spelling lands on one clean label
    CASE LOWER(TRIM(fare_class))
        WHEN 'economy'  THEN 'Economy'
        WHEN 'business' THEN 'Business'
        WHEN 'first'    THEN 'First'
    END AS fare_class,

    -- Fare: uppercase first so 'Rs.' is always matched, then strip "RS." and commas,
    -- then convert the remaining text to a number
    CAST(REPLACE(REPLACE(UPPER(TRIM(fare_amount)), 'RS.', ''), ',', '') AS DECIMAL(10,2)) AS fare_amount,

    CASE LOWER(TRIM(booking_channel))
        WHEN 'website'      THEN 'Website'
        WHEN 'mobile app'   THEN 'Mobile App'
        WHEN 'travel agent' THEN 'Travel Agent'
        WHEN 'call center'  THEN 'Call Center'
    END AS booking_channel,

    CASE LOWER(TRIM(booking_status))
        WHEN 'confirmed' THEN 'Confirmed'
        WHEN 'cancelled' THEN 'Cancelled'
        WHEN 'no-show'   THEN 'No-show'
    END AS booking_status
FROM valid_rows
WHERE rn = 1;   -- keep only the first copy of each booking, which removes duplicates

-- A primary key makes MySQL reject duplicate booking IDs from now on.
-- If this runs without error, your dedupe worked.
ALTER TABLE bookings_clean ADD PRIMARY KEY (booking_id);


-- =====================================================
-- Step 3: Verify the result
-- =====================================================

-- 1. Row count. Expected: 4841
SELECT COUNT(*) FROM bookings_clean;

-- 2. NULLs here mean a date format or text value was missed. Expected: all zeros
SELECT
    SUM(booking_date    IS NULL) AS bad_booking_dates,
    SUM(travel_date     IS NULL) AS bad_travel_dates,
    SUM(fare_class      IS NULL) AS bad_class,
    SUM(booking_channel IS NULL) AS bad_channel,
    SUM(booking_status  IS NULL) AS bad_status,
    SUM(fare_amount     IS NULL) AS bad_fare
FROM bookings_clean;

-- 3. Each column should now have only its clean labels
SELECT fare_class,      COUNT(*) FROM bookings_clean GROUP BY fare_class;       -- 3 rows
SELECT booking_channel, COUNT(*) FROM bookings_clean GROUP BY booking_channel;  -- 4 rows
SELECT booking_status,  COUNT(*) FROM bookings_clean GROUP BY booking_status;   -- 3 rows

-- 4. Logic check: no flight should be dated before its booking. Expected: 0
SELECT COUNT(*) FROM bookings_clean WHERE travel_date < booking_date;

-- 5. Date and fare ranges should look sensible
 SELECT MIN(travel_date), MAX(travel_date), MIN(fare_amount), MAX(fare_amount)
FROM bookings_clean;