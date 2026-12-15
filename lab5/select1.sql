WITH
PointCapacity AS (
    SELECT 
        pp.point_id,
        pp.address,
        COUNT(sp.place_id) AS total_cells
    FROM pickup_point pp
    LEFT JOIN storage_place sp ON pp.point_id = sp.point_id
    GROUP BY pp.point_id, pp.address
),


CalendarDays AS (
    SELECT 
        pc.point_id,
        pc.address,
        pc.total_cells,
        day::date AS cal_date,
        DATE_TRUNC('month', day)::date AS report_month
    FROM PointCapacity pc
    CROSS JOIN generate_series(
        CURRENT_DATE - INTERVAL '6 months',
        CURRENT_DATE,
        '1 day'::interval
    ) AS day
),

DailyOccupancy AS (
    SELECT 
        cd.point_id,
        cd.address,
        cd.total_cells,
        cd.report_month,
        cd.cal_date,
        COUNT(DISTINCT pl.place_id) AS occupied_cells,
        CASE 
            WHEN cd.total_cells > 0 THEN ROUND((COUNT(DISTINCT pl.place_id)::numeric / cd.total_cells) * 100, 2)
            ELSE 0
        END AS daily_load_pct
    FROM CalendarDays cd
    LEFT JOIN placement pl ON cd.point_id = pl.point_id
        AND pl.start_time::date <= cd.cal_date
        AND (pl.end_time IS NULL OR pl.end_time::date >= cd.cal_date)
    GROUP BY cd.point_id, cd.address, cd.total_cells, cd.report_month, cd.cal_date
),

MonthlyOccupancyStats AS (
    SELECT 
        point_id,
        address,
        total_cells,
        report_month,
        MAX(occupied_cells) AS max_simultaneous_places,
        ROUND(AVG(daily_load_pct), 2) AS avg_load_pct,
        COUNT(*) FILTER (WHERE daily_load_pct > 80.0) AS days_over_80_pct
    FROM DailyOccupancy
    GROUP BY point_id, address, total_cells, report_month
),

MonthlyThroughput AS (
    SELECT 
        pl.point_id,
        DATE_TRUNC('month', ro.start_time)::date AS report_month,
        COUNT(DISTINCT cp.cargo_place_id) AS received_places_qty,
        COUNT(DISTINCT iss.cargo_place_id) AS issued_places_qty,
        ROUND(AVG(EXTRACT(EPOCH FROM (COALESCE(pl.end_time, iss.issued_at, NOW()) - pl.start_time)) / 86400)::numeric, 1) AS avg_storage_days

    FROM placement pl
    JOIN receiving_operation ro ON pl.receiving_op_id = ro.receiving_op_id
    JOIN departure d ON ro.registry_id = d.registry_id
    JOIN cargo_place cp ON d.partner_id = cp.partner_id AND d.departure_id = cp.departure_id
    LEFT JOIN issuance iss ON cp.cargo_place_id = iss.cargo_place_id
    GROUP BY pl.point_id, DATE_TRUNC('month', ro.start_time)::date
),


CombinedPointData AS (
    SELECT 
        mos.point_id,
        mos.address,
        mos.report_month,
        COALESCE(mt.received_places_qty, 0) AS received_places,
        COALESCE(mt.issued_places_qty, 0) AS issued_places,
        COALESCE(mt.avg_storage_days, 0) AS avg_storage_days,
        mos.max_simultaneous_places,
        mos.avg_load_pct,
        mos.days_over_80_pct
    FROM MonthlyOccupancyStats mos
    LEFT JOIN MonthlyThroughput mt ON mos.point_id = mt.point_id 
                                  AND mos.report_month = mt.report_month
)


SELECT 
    point_id,
    address,
    TO_CHAR(report_month, 'YYYY-MM') AS month,
    received_places,
    issued_places,
    avg_storage_days,
    max_simultaneous_places,
    avg_load_pct,
    days_over_80_pct,
    ROUND((avg_load_pct - LAG(avg_load_pct) OVER (
        PARTITION BY point_id 
        ORDER BY report_month
    ))::numeric, 2) AS load_change_vs_prev_month

FROM CombinedPointData
WHERE received_places > 0 OR max_simultaneous_places > 0
ORDER BY report_month DESC, point_id ASC;





WITH
PointCapacity AS (
    SELECT 
        pp.point_id,
        pp.address,
        COUNT(sp.place_id) AS total_cells
    FROM pickup_point pp
    LEFT JOIN storage_place sp ON pp.point_id = sp.point_id
    GROUP BY pp.point_id, pp.address
),

CalendarDays AS (
    SELECT 
        pc.point_id,
        pc.address,
        pc.total_cells,
        day::date AS cal_date,
        DATE_TRUNC('month', day)::date AS report_month
    FROM PointCapacity pc
    CROSS JOIN generate_series(
        CURRENT_DATE - INTERVAL '3 months',
        CURRENT_DATE,
        '1 day'::interval
    ) AS day
),

DailyOccupancy AS (
    SELECT 
        cd.point_id,
        cd.report_month,
        COUNT(DISTINCT pl.place_id) AS occupied_cells,
        CASE 
            WHEN cd.total_cells > 0 
            THEN ROUND((COUNT(DISTINCT pl.place_id)::numeric / cd.total_cells) * 100, 2)
            ELSE 0 
        END AS daily_load_pct
    FROM CalendarDays cd
    LEFT JOIN placement pl ON cd.point_id = pl.point_id
        AND pl.start_time::date <= cd.cal_date
        AND (pl.end_time IS NULL OR pl.end_time::date >= cd.cal_date)
    GROUP BY cd.point_id, cd.report_month, cd.cal_date, cd.total_cells
),

MonthlyTotals AS (
    SELECT 
        pc.point_id,
        pc.address,
        doc.report_month,
        ROUND(AVG(doc.daily_load_pct), 2) AS avg_load_pct,
        COUNT(DISTINCT cp.cargo_place_id) AS received_places,
        COUNT(DISTINCT iss.cargo_place_id) AS issued_places,
        (COUNT(DISTINCT cp.cargo_place_id) + COUNT(DISTINCT iss.cargo_place_id)) AS total_processed_places
    FROM PointCapacity pc
    JOIN DailyOccupancy doc ON pc.point_id = doc.point_id
    LEFT JOIN placement pl ON pc.point_id = pl.point_id
    LEFT JOIN receiving_operation ro ON pl.receiving_op_id = ro.receiving_op_id 
                                    AND doc.report_month = DATE_TRUNC('month', ro.start_time)::date
    LEFT JOIN departure d ON ro.registry_id = d.registry_id
    LEFT JOIN cargo_place cp ON d.partner_id = cp.partner_id AND d.departure_id = cp.departure_id
    LEFT JOIN issuance iss ON cp.cargo_place_id = iss.cargo_place_id
    GROUP BY pc.point_id, pc.address, doc.report_month
),

RankedPoints AS (
    SELECT 
        point_id,
        address,
        TO_CHAR(report_month, 'YYYY-MM') AS month,
        avg_load_pct,
        total_processed_places,

        DENSE_RANK() OVER (
            PARTITION BY report_month 
            ORDER BY avg_load_pct DESC
        ) AS rank_by_load,

        DENSE_RANK() OVER (
            PARTITION BY report_month 
            ORDER BY total_processed_places DESC
        ) AS rank_by_processed
    FROM MonthlyTotals
    WHERE total_processed_places > 0 OR avg_load_pct > 0
)

SELECT 
    rank_by_load,
    point_id,
    address,
    month,
    avg_load_pct,
    total_processed_places,
    rank_by_processed
FROM RankedPoints
ORDER BY month DESC, rank_by_load ASC
LIMIT 5;
