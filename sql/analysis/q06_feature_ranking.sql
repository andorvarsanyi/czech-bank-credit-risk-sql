/* Q6. Which characteristics separate good from troubled loans best?
   Univariate measures, computed in pure SQL on all 682 loans:
   * Information Value = sum of the bin contributions in v_woe_bins.
     Siddiqi's (2017) rule of thumb: < 0.02 useless, 0.02-0.1 weak,
     0.1-0.3 medium, 0.3-0.5 strong, > 0.5 suspiciously strong (check for
     leakage, artefacts or tiny bins before trusting it).
   * AUC via the Mann-Whitney rank-sum identity (Hanley & McNeil, 1982):
       AUC = (sum of ranks of troubled loans - nb(nb+1)/2) / (nb * ng)
     with average ranks for ties; yes/no flags enter as 0/1.
     Reported in the "riskier" direction: 0.5 = no information.
   feature_group says what kind of information it is and whether it is
   time-stamped before the grant (see v_feature_long). */
SET search_path = bank;

WITH iv AS (
    SELECT feature, feature_group, feature_type, sum(iv_part) AS iv, bool_or(small_bin) AS has_small_bin
    FROM v_woe_bins
    GROUP BY feature, feature_group, feature_type
),
scored AS (                      -- numeric features + yes/no flags as 0/1
    SELECT feature, is_default, x FROM v_feature_long WHERE x IS NOT NULL
    UNION ALL
    SELECT feature, is_default, (val = 'true')::INT::FLOAT8
    FROM v_flag_long WHERE val IN ('true', 'false')
),
ranked AS (
    SELECT feature, is_default,
           rank() OVER w + (count(*) OVER (PARTITION BY feature, x) - 1) / 2.0 AS avg_rank
    FROM scored
    WINDOW w AS (PARTITION BY feature ORDER BY x)
),
auc AS (
    SELECT feature,
           count(*) AS n_auc,
           (sum(avg_rank) FILTER (WHERE is_default)
             - count(*) FILTER (WHERE is_default) * (count(*) FILTER (WHERE is_default) + 1) / 2.0)
           / (count(*) FILTER (WHERE is_default) * count(*) FILTER (WHERE NOT is_default)) AS auc_high_is_risky
    FROM ranked
    GROUP BY feature
)
SELECT iv.feature,
       iv.feature_group,
       iv.feature_type,
       round(iv.iv::NUMERIC, 3) AS information_value,
       CASE WHEN iv.iv > 0.5   THEN 'suspicious (> 0.5)'
            WHEN iv.iv >= 0.3  THEN 'strong'
            WHEN iv.iv >= 0.1  THEN 'medium'
            WHEN iv.iv >= 0.02 THEN 'weak'
            ELSE 'not useful' END                                     AS iv_strength,
       iv.has_small_bin,
       round(greatest(a.auc_high_is_risky, 1 - a.auc_high_is_risky)::NUMERIC, 3) AS auc,
       a.n_auc,
       CASE WHEN a.auc_high_is_risky IS NULL THEN NULL
            WHEN a.auc_high_is_risky >= 0.5 THEN 'higher = riskier'
            ELSE 'lower = riskier' END                                AS direction
FROM iv
LEFT JOIN auc a USING (feature)
ORDER BY iv.iv DESC;
