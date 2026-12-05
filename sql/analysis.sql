-- PostgreSQL. Import data/events_synthetic.csv into events(user_id text,
-- event_time timestamp, event_name text, channel text, device text, revenue numeric).
-- For comparable results, use the same observation cutoff as the Python report.

-- 1. Registrations and any seven-day buyer by signup channel
-- This is a raw purchase-event definition, not an ordered-funnel conversion.
WITH registered AS (
  SELECT user_id, MIN(event_time) AS signup_time, MIN(channel) AS channel
  FROM events WHERE event_name='signup' GROUP BY user_id
), buyer_7d AS (
  SELECT DISTINCT e.user_id
  FROM events e JOIN registered r USING(user_id)
  WHERE e.event_name='purchase' AND e.event_time >= r.signup_time
    AND e.event_time < r.signup_time + INTERVAL '7 days'
)
SELECT r.channel, COUNT(*) AS registered_users,
       COUNT(b.user_id) AS buyers_7d,
       ROUND(COUNT(b.user_id)::numeric / NULLIF(COUNT(*),0),4) AS purchase_cr_7d
FROM registered r LEFT JOIN buyer_7d b USING(user_id)
GROUP BY r.channel ORDER BY registered_users DESC;

-- 2. Ordered seven-day funnel with complete signup follow-up.
-- At each step, the earliest valid event leaves the broadest window for the next step.
WITH registered AS (
  SELECT user_id, MIN(event_time) AS signup_time FROM events
  WHERE event_name='signup' GROUP BY user_id
), mature AS (
  SELECT user_id, signup_time, signup_time + INTERVAL '7 days' AS window_end
  FROM registered
  WHERE signup_time + INTERVAL '7 days' <= TIMESTAMP '2026-10-21 23:59:59'
), viewed AS (
  SELECT m.user_id, m.window_end, MIN(e.event_time) AS reached_at
  FROM mature m JOIN events e ON e.user_id=m.user_id
    AND e.event_name='view_item'
    AND e.event_time > m.signup_time AND e.event_time < m.window_end
  GROUP BY m.user_id, m.window_end
), carted AS (
  SELECT v.user_id, v.window_end, MIN(e.event_time) AS reached_at
  FROM viewed v JOIN events e ON e.user_id=v.user_id
    AND e.event_name='add_to_cart'
    AND e.event_time > v.reached_at AND e.event_time < v.window_end
  GROUP BY v.user_id, v.window_end
), checkout AS (
  SELECT c.user_id, c.window_end, MIN(e.event_time) AS reached_at
  FROM carted c JOIN events e ON e.user_id=c.user_id
    AND e.event_name='begin_checkout'
    AND e.event_time > c.reached_at AND e.event_time < c.window_end
  GROUP BY c.user_id, c.window_end
), purchased AS (
  SELECT c.user_id
  FROM checkout c JOIN events e ON e.user_id=c.user_id
    AND e.event_name='purchase'
    AND e.event_time > c.reached_at AND e.event_time < c.window_end
  GROUP BY c.user_id
), counts AS (
  SELECT 1 AS stage_order, 'signup' AS stage, COUNT(*) AS users FROM mature
  UNION ALL SELECT 2, 'view_item', COUNT(*) FROM viewed
  UNION ALL SELECT 3, 'add_to_cart', COUNT(*) FROM carted
  UNION ALL SELECT 4, 'begin_checkout', COUNT(*) FROM checkout
  UNION ALL SELECT 5, 'purchase', COUNT(*) FROM purchased
)
SELECT stage, users FROM counts ORDER BY stage_order;

-- 3. Day-7 retention (only users with a fully observable 7th day)
WITH users AS (
  SELECT user_id, MIN(event_time) AS signup_time FROM events
  WHERE event_name='signup' GROUP BY user_id
), eligible AS (
 SELECT * FROM users WHERE signup_time + INTERVAL '8 days' <= TIMESTAMP '2026-10-21 23:59:59'
)
SELECT COUNT(*) AS eligible_users,
 COUNT(*) FILTER (WHERE EXISTS(
 SELECT 1 FROM events e WHERE e.user_id=eligible.user_id AND e.event_name <> 'signup'
   AND e.event_time >= eligible.signup_time + INTERVAL '7 days'
   AND e.event_time < eligible.signup_time + INTERVAL '8 days')) AS retained_d7
FROM eligible;
