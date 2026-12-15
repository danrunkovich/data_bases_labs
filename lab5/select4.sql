WITH 
PartnerMonthlyPayouts AS (
    SELECT 
        p.partner_id,
        p.org_name,
        DATE_TRUNC('month', pp.processed_at)::date AS report_month,
        ROUND(SUM(pp.amount_rub)::numeric, 2) AS total_accrual_rub
    FROM partner p
    JOIN partner_contract pc ON p.partner_id = pc.partner_id
    JOIN partner_payout pp ON pc.contract_id = pp.contract_id
    GROUP BY p.partner_id, p.org_name, DATE_TRUNC('month', pp.processed_at)::date
),

PartnerMonthlyCargoPlaces AS (
    SELECT 
        d.partner_id,
        DATE_TRUNC('month', tr.created_at)::date AS report_month,
        COUNT(DISTINCT cp.cargo_place_id) AS total_places_count
    FROM departure d
    JOIN transfer_registry tr ON d.registry_id = tr.registry_id
    JOIN cargo_place cp ON d.partner_id = cp.partner_id AND d.departure_id = cp.departure_id
    GROUP BY d.partner_id, DATE_TRUNC('month', tr.created_at)::date
),

PartnerMetrics AS (
    SELECT 
        pmp.partner_id,
        pmp.org_name,
        pmp.report_month,
        pmp.total_accrual_rub,
        COALESCE(pmc.total_places_count, 0) AS total_places_count,
        -- Средняя стоимость обслуживания одного грузового места:
        CASE 
            WHEN COALESCE(pmc.total_places_count, 0) > 0 
            THEN ROUND((pmp.total_accrual_rub / pmc.total_places_count)::numeric, 2)
            ELSE pmp.total_accrual_rub 
        END AS avg_cost_per_place
    FROM PartnerMonthlyPayouts pmp
    LEFT JOIN PartnerMonthlyCargoPlaces pmc ON pmp.partner_id = pmc.partner_id 
                                           AND pmp.report_month = pmc.report_month
)


SELECT 
    partner_id,
    org_name,
    TO_CHAR(report_month, 'YYYY-MM') AS month,
    total_places_count,
    total_accrual_rub,
    avg_cost_per_place,
    ROUND(SUM(total_accrual_rub) OVER (
        PARTITION BY partner_id 
        ORDER BY report_month
    )::numeric, 2) AS cumulative_total_rub,
    ROUND((total_accrual_rub - LAG(total_accrual_rub) OVER (
        PARTITION BY partner_id 
        ORDER BY report_month
    ))::numeric, 2) AS diff_vs_prev_month_rub,
    ROUND(AVG(total_accrual_rub) OVER (
        PARTITION BY partner_id 
        ORDER BY report_month 
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    )::numeric, 2) AS rolling_avg_3_months_rub,
    DENSE_RANK() OVER (
        PARTITION BY report_month 
        ORDER BY total_accrual_rub DESC
    ) AS partner_rank_in_month

FROM PartnerMetrics
ORDER BY report_month DESC, total_accrual_rub DESC;
