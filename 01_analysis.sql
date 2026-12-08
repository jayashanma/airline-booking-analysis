-- =====================================================
-- PHASE 1: Setup - Airline Booking Data Analysis
-- =====================================================

CREATE DATABASE airline_project;
USE airline_project;

-- All columns are VARCHAR so the messy raw data imports without errors.
-- We convert to proper types during cleaning.
CREATE TABLE bookings_raw (
    booking_id       VARCHAR(20),
    passenger_id     VARCHAR(20),
    passenger_name   VARCHAR(100),
    flight_number    VARCHAR(10),
    origin           VARCHAR(5),
    destination      VARCHAR(5),
    booking_date     VARCHAR(20),
    travel_date      VARCHAR(20),
    fare_class       VARCHAR(20),
    fare_amount      VARCHAR(20),
    booking_channel  VARCHAR(30),
    booking_status   VARCHAR(20)
);

-- Check 1: Count all rows. Expected result: 5150
SELECT COUNT(*) AS total_rows
FROM bookings_raw;

-- Check 2: Look at the first 20 rows to see the messy data
SELECT *
FROM bookings_raw
LIMIT 20;