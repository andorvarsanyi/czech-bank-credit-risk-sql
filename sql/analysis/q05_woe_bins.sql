/* Q5. Weight of Evidence by coarse class for every candidate characteristic
   (the first step of building a bank scorecard; Siddiqi, 2017).
   Binning, smoothing and WoE live in the view bank.v_woe_bins
   (sql/05_views.sql). small_bin flags classes with < 5% of loans, which a
   production scorecard would merge with a neighbour. */
SET search_path = bank;

SELECT feature_group,
       feature,
       bin,
       bin_label,
       n,
       bad,
       round(100 * default_rate, 1)  AS default_rate_pct,
       round(woe::NUMERIC, 3)        AS woe,
       round(iv_part::NUMERIC, 4)    AS iv_contribution,
       small_bin
FROM v_woe_bins
ORDER BY feature, bin;
