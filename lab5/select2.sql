WITH
CargoPlacesFittingCheck AS (
    SELECT 
        ct.trip_id,
        cp.cargo_place_id,
        CASE 
            WHEN NOT EXISTS (
                SELECT 1 
                FROM storage_place sp 
                WHERE sp.point_id = ct.receiver_point_id
                  AND sp.length_m >= cp.length_m
                  AND sp.width_m  >= cp.width_m
                  AND sp.height_m >= cp.height_m
            ) THEN 1
            ELSE 0
        END AS is_oversized
    FROM courier_trip ct
    JOIN transfer_registry tr ON ct.registry_id = tr.registry_id
    JOIN departure d ON tr.registry_id = d.registry_id
    JOIN cargo_place cp ON d.partner_id = cp.partner_id 
                        AND d.departure_id = cp.departure_id
),


TripLevelStats AS (
    SELECT 
        ct.trip_id,
        ct.receiver_point_id AS point_id,
        DATE_TRUNC('month', ct.departure_time)::date AS report_month,

        COUNT(DISTINCT cp.cargo_place_id) AS places_by_registry,
        COUNT(DISTINCT ca.act_id) FILTER (WHERE ca.status = 'в силе') AS discrepancy_acts_count,
        COALESCE(SUM(cpf.is_oversized), 0) AS oversized_places_count,

        CASE 
            WHEN (COUNT(DISTINCT ca.act_id) FILTER (WHERE ca.status = 'в силе') > 0)
              OR (COALESCE(SUM(cpf.is_oversized), 0) > 0)
            THEN 1 
            ELSE 0 
        END AS is_problematic_trip
        
    FROM courier_trip ct
    JOIN transfer_registry tr ON ct.registry_id = tr.registry_id
    LEFT JOIN departure d ON tr.registry_id = d.registry_id
    LEFT JOIN cargo_place cp ON d.partner_id = cp.partner_id 
                            AND d.departure_id = cp.departure_id
    LEFT JOIN CargoPlacesFittingCheck cpf ON ct.trip_id = cpf.trip_id 
                                         AND cp.cargo_place_id = cpf.cargo_place_id
    LEFT JOIN receiving_operation ro ON tr.registry_id = ro.registry_id
    LEFT JOIN collision_act ca ON ro.receiving_op_id = ca.receiving_op_id
    GROUP BY ct.trip_id, ct.receiver_point_id, DATE_TRUNC('month', ct.departure_time)::date
),


PointMonthlySummary AS (
    SELECT 
        tls.point_id,
        pp.address AS point_address,
        tls.report_month,

        -- Общее число прибывших рейсов:
        COUNT(tls.trip_id) AS total_trips,

        -- Суммарно мест по реестрам:
        SUM(tls.places_by_registry) AS total_places_by_registry,

        -- Всего актов расхождений:
        SUM(tls.discrepancy_acts_count) AS total_discrepancy_acts,

        -- Всего негабаритных мест, не влезших в ячейки:
        SUM(tls.oversized_places_count) AS total_oversized_places,

        -- Суммарное число всех зафиксированных нарушений (акты + негабарит):
        (SUM(tls.discrepancy_acts_count) + SUM(tls.oversized_places_count)) AS total_violations,

        -- Фактически принятые стандартные места (реестр минус акты и минус негабарит):
        GREATEST(0, SUM(tls.places_by_registry) 
                  - SUM(tls.discrepancy_acts_count) 
                  - SUM(tls.oversized_places_count)) AS actually_received_places,

        -- Процент рейсов с расхождениями / нарушениями:
        ROUND((SUM(tls.is_problematic_trip)::numeric / COUNT(tls.trip_id) * 100), 2) AS problem_trips_pct,

        -- Среднее количество нарушений на один рейс:
        ROUND(((SUM(tls.discrepancy_acts_count) + SUM(tls.oversized_places_count))::numeric / COUNT(tls.trip_id)), 2) AS avg_violations_per_trip

    FROM TripLevelStats tls
    JOIN pickup_point pp ON tls.point_id = pp.point_id
    GROUP BY tls.point_id, pp.address, tls.report_month
)


SELECT 
    point_id,
    point_address,
    TO_CHAR(report_month, 'YYYY-MM') AS month,
    total_trips,
    total_places_by_registry,
    actually_received_places,
    total_discrepancy_acts,
    total_oversized_places,
    total_violations,
    problem_trips_pct,
    avg_violations_per_trip,
    
    -- Изменение среднего количества нарушений относительно предыдущего месяца:
    ROUND((avg_violations_per_trip - LAG(avg_violations_per_trip) OVER (
        PARTITION BY point_id 
        ORDER BY report_month
    ))::numeric, 2) AS violations_change_vs_prev_month

FROM PointMonthlySummary
WHERE total_trips >= 1
ORDER BY 
    problem_trips_pct DESC, 
    avg_violations_per_trip DESC;
