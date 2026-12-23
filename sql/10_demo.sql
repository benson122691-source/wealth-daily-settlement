-- 10 示範：把淨值打錯，看系統抓不抓得到。要先跑過 00，跑完會改回正常
USE WealthDB;                                                 -- 切換資料庫
GO
-- 第 1 步：假裝有人把 13 打成 130
UPDATE dbo.fund_nav SET nav = 130 WHERE fund_id = 1 AND nav_date = '20261229';
EXEC dbo.usp_run_daily_batch '20261229';                      -- 跑每日批次，程式不會報錯
EXEC dbo.usp_batch_report '20261229';                         -- 但報告顯示「有異常」，並說是哪支基金
GO
-- 第 2 步：改回正確的淨值，重跑一次
UPDATE dbo.fund_nav SET nav = 13 WHERE fund_id = 1 AND nav_date = '20261229';
EXEC dbo.usp_run_daily_batch '20261229';                      -- 重跑，不會變兩份
EXEC dbo.usp_batch_report '20261229';                         -- 報告變回「正常」
GO
