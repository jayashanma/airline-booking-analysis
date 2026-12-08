-- =====================================================
-- PHASE 3: SQL analysis
-- =====================================================

USE airline_project;

-- Query 1: Overall KPIs
-- A true condition equals 1, so SUM(status = 'X') counts the rows with that status.
-- CASE inside SUM adds up fares only for the rows we want.
SELECT
    COUNT(*)                                   AS total_bookings,
    SUM(booking_status = 'Confirmed')          AS confirmed,
    SUM(booking_status = 'Cancelled')          AS cancelled,
    SUM(booking_status = 'No-show')            AS no_show,
    SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END)  AS confirmed_revenue,
    ROUND(AVG(CASE WHEN booking_status = 'Confirmed' THEN fare_amount END), 2) AS avg_confirmed_fare,
    -- Value of tickets that were cancelled: the revenue "leakage" for your insights
    SUM(CASE WHEN booking_status = 'Cancelled' THEN fare_amount ELSE 0 END)  AS cancelled_value
FROM bookings_clean;


-- Query 2: Top 5 routes by revenue
-- A route is the origin and destination together (MAA -> BLR is not BLR -> MAA).
SELECT
    CONCAT(origin, ' -> ', destination) AS route,
    COUNT(*)                            AS total_bookings,
    SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
FROM bookings_clean
GROUP BY origin, destination
ORDER BY revenue DESC
LIMIT 5;


-- Query 3: Rank every route and show its share of total revenue
-- The CTE calculates revenue per route first, so the main query stays readable.
-- RANK() OVER (ORDER BY ...) is a window function: it adds a rank column
-- without collapsing the rows like GROUP BY does.
-- SUM(revenue) OVER () with empty brackets gives the grand total on every row,
-- which lets us calculate each route's percentage share.
WITH route_revenue AS (
    SELECT
        CONCAT(origin, ' -> ', destination) AS route,
        COUNT(*) AS total_bookings,
        SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
    FROM bookings_clean
    GROUP BY origin, destination
)
SELECT
    route,
    total_bookings,
    revenue,
    RANK() OVER (ORDER BY revenue DESC)            AS revenue_rank,
    ROUND(100 * revenue / SUM(revenue) OVER (), 1) AS pct_of_total_revenue
FROM route_revenue
ORDER BY revenue_rank
LIMIT 10;

-- Query 4: Monthly bookings and revenue (by travel month), with month-over-month change
-- LAG() looks at the previous row in the ordering, here the previous month's revenue.
-- The CTE groups the data first, then the main query adds the percentage change.
WITH monthly AS (
    SELECT
        MONTH(travel_date)     AS month_no,
        MONTHNAME(travel_date) AS month_name,
        COUNT(*)               AS total_bookings,
        SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
    FROM bookings_clean
    GROUP BY MONTH(travel_date), MONTHNAME(travel_date)
)
SELECT
    month_name,
    total_bookings,
    revenue,
    ROUND(100 * (revenue - LAG(revenue) OVER (ORDER BY month_no))
              / LAG(revenue) OVER (ORDER BY month_no), 1) AS mom_change_pct
FROM monthly
ORDER BY month_no;   -- the first month has no previous month, so its change is NULL


-- Query 5: Which day of the week do people travel on?
-- Grouping and sorting by WEEKDAY() (0 = Monday) keeps the days in calendar order
-- instead of alphabetical order.
SELECT
    DAYNAME(travel_date) AS weekday,
    COUNT(*)             AS total_bookings,
    SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
FROM bookings_clean
GROUP BY WEEKDAY(travel_date), DAYNAME(travel_date)
ORDER BY WEEKDAY(travel_date);


-- Query 6: When do people actually BOOK? (different from when they travel)
-- We group by year AND month, because people book months ahead,
-- so tickets for early 2025 flights were bought in late 2024.
SELECT
    DATE_FORMAT(booking_date, '%Y-%m') AS booking_month,
    COUNT(*)                           AS bookings_made
FROM bookings_clean
GROUP BY DATE_FORMAT(booking_date, '%Y-%m')
ORDER BY booking_month;

-- Query 7: Cancellation and no-show rate by fare class
-- A rate = cancelled bookings / all bookings in that group.
-- SUM(booking_status = 'Cancelled') counts the cancelled rows, as in Query 1.
SELECT
    fare_class,
    COUNT(*)                                              AS total_bookings,
    SUM(booking_status = 'Cancelled')                     AS cancelled,
    SUM(booking_status = 'No-show')                       AS no_show,
    ROUND(100 * SUM(booking_status = 'Cancelled') / COUNT(*), 1) AS cancel_rate_pct,
    ROUND(100 * SUM(booking_status = 'No-show')   / COUNT(*), 1) AS noshow_rate_pct,
    SUM(CASE WHEN booking_status = 'Cancelled' THEN fare_amount ELSE 0 END) AS cancelled_value
FROM bookings_clean
GROUP BY fare_class
ORDER BY cancel_rate_pct DESC;


-- Query 8: The same breakdown by booking channel
SELECT
    booking_channel,
    COUNT(*)                                              AS total_bookings,
    SUM(booking_status = 'Cancelled')                     AS cancelled,
    SUM(booking_status = 'No-show')                       AS no_show,
    ROUND(100 * SUM(booking_status = 'Cancelled') / COUNT(*), 1) AS cancel_rate_pct,
    ROUND(100 * SUM(booking_status = 'No-show')   / COUNT(*), 1) AS noshow_rate_pct,
    SUM(CASE WHEN booking_status = 'Cancelled' THEN fare_amount ELSE 0 END) AS cancelled_value
FROM bookings_clean
GROUP BY booking_channel
ORDER BY cancel_rate_pct DESC;


-- Query 9: Routes with the highest cancellation rate
-- HAVING filters AFTER grouping (WHERE filters before). We skip routes with
-- fewer than 100 bookings, since a rate based on a few rows is unreliable.
SELECT
    CONCAT(origin, ' -> ', destination) AS route,
    COUNT(*)                            AS total_bookings,
    SUM(booking_status = 'Cancelled')   AS cancelled,
    ROUND(100 * SUM(booking_status = 'Cancelled') / COUNT(*), 1) AS cancel_rate_pct
FROM bookings_clean
GROUP BY origin, destination
HAVING COUNT(*) >= 100
ORDER BY cancel_rate_pct DESC
LIMIT 5;


-- Query 10: Revenue by customer segment
-- Two CTEs chained together:
--   passenger_summary: one row per passenger with their booking count and revenue
--   segmented: labels each passenger with a segment based on booking count
-- Revenue counts Confirmed bookings only, as before.
WITH passenger_summary AS (
    SELECT
        passenger_id,
        COUNT(*) AS total_bookings,
        SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
    FROM bookings_clean
    GROUP BY passenger_id
),
segmented AS (
    SELECT *,
        CASE
            WHEN total_bookings = 1             THEN 'One-time'
            WHEN total_bookings BETWEEN 2 AND 3 THEN 'Occasional (2-3)'
            ELSE                                     'Frequent (4+)'
        END AS segment
    FROM passenger_summary
)
-- SUM(...) OVER () gives the grand total, so we can show each segment's percentage share.
SELECT
    segment,
    COUNT(*)                                             AS passengers,
    SUM(total_bookings)                                  AS bookings,
    SUM(revenue)                                         AS revenue,
    ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)     AS pct_of_passengers,
    ROUND(100 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1) AS pct_of_revenue
FROM segmented
GROUP BY segment
ORDER BY revenue DESC;


-- Query 11: Top 10 passengers by revenue
-- The CTE totals each passenger first, then RANK() orders them.
WITH passenger_totals AS (
    SELECT
        passenger_id,
        passenger_name,
        COUNT(*) AS total_bookings,
        SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
    FROM bookings_clean
    GROUP BY passenger_id, passenger_name
)
SELECT
    passenger_id,
    passenger_name,
    total_bookings,
    revenue,
    RANK() OVER (ORDER BY revenue DESC) AS revenue_rank
FROM passenger_totals
ORDER BY revenue_rank
LIMIT 10;

-- Query 12: Average fare and revenue share by fare class (confirmed bookings only)
SELECT
    fare_class,
    SUM(booking_status = 'Confirmed') AS confirmed_bookings,
    ROUND(AVG(CASE WHEN booking_status = 'Confirmed' THEN fare_amount END), 0) AS avg_fare,
    MIN(fare_amount) AS min_fare,
    MAX(fare_amount) AS max_fare,
    SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue,
    ROUND(100 * SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END)
              / SUM(SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END)) OVER (), 1)
        AS pct_of_revenue
FROM bookings_clean
GROUP BY fare_class
ORDER BY avg_fare DESC;


-- Query 13: JOIN practice - add a small lookup table for carriers
-- The first 2 characters of flight_number are the carrier code.
-- Labels are neutral on purpose: this is synthetic data, so don't attach it
-- to real airline names.
DROP TABLE IF EXISTS carriers;
CREATE TABLE carriers (
    carrier_code  VARCHAR(2) PRIMARY KEY,
    carrier_label VARCHAR(30)
);
INSERT INTO carriers VALUES ('6E', 'Carrier 6E'), ('AI', 'Carrier AI');

-- JOIN matches each booking to its carrier row using the code
SELECT
    c.carrier_label,
    COUNT(*) AS total_bookings,
    SUM(CASE WHEN b.booking_status = 'Confirmed' THEN b.fare_amount ELSE 0 END) AS revenue,
    ROUND(100 * SUM(b.booking_status = 'Cancelled') / COUNT(*), 1) AS cancel_rate_pct
FROM bookings_clean AS b
JOIN carriers AS c
  ON c.carrier_code = LEFT(b.flight_number, 2)
GROUP BY c.carrier_label;


-- Query 14: Top 3 routes inside each fare class
-- PARTITION BY restarts the ranking for each fare class, so we get
-- a separate top 3 per class, unlike plain RANK() which ranks everything together.
-- A window function can't go in WHERE, so we rank in one CTE and filter outside it.
WITH class_route AS (
    SELECT
        fare_class,
        CONCAT(origin, ' -> ', destination) AS route,
        SUM(CASE WHEN booking_status = 'Confirmed' THEN fare_amount ELSE 0 END) AS revenue
    FROM bookings_clean
    GROUP BY fare_class, origin, destination
),
ranked AS (
    SELECT *,
           RANK() OVER (PARTITION BY fare_class ORDER BY revenue DESC) AS rnk
    FROM class_route
)
SELECT fare_class, route, revenue, rnk
FROM ranked
WHERE rnk <= 3
ORDER BY fare_class, rnk;