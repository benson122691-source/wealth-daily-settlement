-- 08 測試：要在剛跑完 01 到 07 的乾淨資料上執行，最後會列出每一項「通過」或「失敗」
USE WealthDB;                                                 -- 切換資料庫
GO
SET NOCOUNT ON;                                               -- 不顯示「幾個資料列受影響」
IF EXISTS (SELECT 1 FROM dbo.fund_orders)                     -- 已經有人買過，數字會對不上
    THROW 50099, N'請先跑 01、02 清空資料，再跑測試', 1;      -- 停下來，不繼續測
DROP TABLE IF EXISTS #result;                                 -- 刪掉上次的測試結果
CREATE TABLE #result (                                        -- 暫存表，放測試結果
    test_no   INT,                                            -- 第幾項
    test_name NVARCHAR(50),                                   -- 測什麼
    expected  NVARCHAR(100),                                  -- 預期
    actual    NVARCHAR(100)                                   -- 實際
);
DECLARE @units DECIMAL(18,4);                                 -- 接 SP 回傳的單位數
DECLARE @msg   NVARCHAR(100);                                 -- 接錯誤代號

-- 測試 1：王小明第一次買，10000 ÷ 12.5 = 800 單位
EXEC dbo.usp_buy_fund 101, 1, '20261228', 10000, @units OUTPUT;  -- 買，並接回單位數
INSERT INTO #result                                           -- 記下結果
SELECT 1, N'第一次買：餘額 / 持有 / 回傳單位', N'40000.00 / 800.0000 / 800.0000',
       CONCAT(a.balance, N' / ', h.units, N' / ', @units)     -- 三個數字接成一串
FROM dbo.accounts AS a JOIN dbo.holdings AS h ON h.account_id = a.account_id
WHERE a.account_id = 101;

-- 測試 2：同一支再買 5000，單位數要累加成 1200
EXEC dbo.usp_buy_fund 101, 1, '20261228', 5000;               -- 不接回傳值也可以
INSERT INTO #result
SELECT 2, N'再買一次：餘額 / 持有', N'35000.00 / 1200.0000',
       CONCAT(a.balance, N' / ', h.units)
FROM dbo.accounts AS a JOIN dbo.holdings AS h ON h.account_id = a.account_id
WHERE a.account_id = 101;

-- 測試 3：餘額不足，要被擋下，錢不能少
SET @msg = N'沒有出錯';                                       -- 先假設沒擋到
BEGIN TRY EXEC dbo.usp_buy_fund 102, 1, '20261228', 999999; END TRY  -- 陳美玲只有 8000
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;       -- 記下錯誤代號
INSERT INTO #result
SELECT 3, N'餘額不足：錯誤代號 / 餘額', N'50003 / 8000.00', CONCAT(@msg, N' / ', balance)
FROM dbo.accounts WHERE account_id = 102;

-- 測試 4：當天沒有淨值
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_buy_fund 101, 1, '20270101', 1000; END TRY    -- 這天沒有淨值
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;
INSERT INTO #result VALUES (4, N'沒有淨值：錯誤代號', N'50002', @msg);

-- 測試 5：金額是 0
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_buy_fund 101, 1, '20261228', 0; END TRY       -- 金額不合理
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;
INSERT INTO #result VALUES (5, N'金額是 0：錯誤代號', N'50001', @msg);

-- 測試 6：帳號不存在
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_buy_fund 999, 1, '20261228', 1000; END TRY    -- 沒有 999
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;
INSERT INTO #result VALUES (6, N'帳號不存在：錯誤代號', N'50003', @msg);

-- 測試 7：最重要。扣錢、加單位數都做完了，寫紀錄才失敗，前兩步要一起還原
ALTER TABLE dbo.fund_orders WITH NOCHECK                      -- 故意加一條規則
    ADD CONSTRAINT ck_test_fail CHECK (amount <> 777);        -- 不准寫入 777，讓【5】失敗
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_buy_fund 101, 1, '20261228', 777; END TRY     -- 買 777 元
BEGIN CATCH SET @msg = N'有擋下'; END CATCH;
ALTER TABLE dbo.fund_orders DROP CONSTRAINT ck_test_fail;     -- 測完拿掉規則
INSERT INTO #result
SELECT 7, N'做到一半失敗：結果 / 餘額 / 持有', N'有擋下 / 35000.00 / 1200.0000',
       CONCAT(@msg, N' / ', a.balance, N' / ', h.units)       -- 跟測試 2 一樣，代表有還原
FROM dbo.accounts AS a JOIN dbo.holdings AS h ON h.account_id = a.account_id
WHERE a.account_id = 101;

-- 測試 8：結算 12/28。陳美玲先買 2000 元基金 2，2000 ÷ 10 = 200 單位
EXEC dbo.usp_buy_fund 102, 2, '20261228', 2000;               -- 餘額 8000 變 6000
EXEC dbo.usp_daily_settle '20261228';                         -- 結算
INSERT INTO #result
SELECT 8, N'結算 12/28：王小明 / 陳美玲', N'50000.00 / 8000.00',
       CONCAT(SUM(CASE WHEN customer_id = 1 THEN total_asset ELSE 0 END), N' / ',
              SUM(CASE WHEN customer_id = 2 THEN total_asset ELSE 0 END))
FROM dbo.daily_assets WHERE asset_date = '20261228';

-- 測試 9：同一天再跑一次，還是 2 列，總額不變
EXEC dbo.usp_daily_settle '20261228';                         -- 重跑
INSERT INTO #result
SELECT 9, N'重跑 12/28：列數 / 總額', N'2 / 58000.00', CONCAT(COUNT(*), N' / ', SUM(total_asset))
FROM dbo.daily_assets WHERE asset_date = '20261228';

-- 測試 10：12/29 淨值變了，總資產跟著變
EXEC dbo.usp_daily_settle '20261229';                         -- 35000+1200×13、6000+200×9.9
INSERT INTO #result
SELECT 10, N'結算 12/29：王小明 / 陳美玲', N'50600.00 / 7980.00',
       CONCAT(SUM(CASE WHEN customer_id = 1 THEN total_asset ELSE 0 END), N' / ',
              SUM(CASE WHEN customer_id = 2 THEN total_asset ELSE 0 END))
FROM dbo.daily_assets WHERE asset_date = '20261229';

-- 測試 11：缺淨值的日期不能結算，也不能留下資料
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_daily_settle '20270101'; END TRY       -- 這天沒有淨值
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;
INSERT INTO #result
SELECT 11, N'缺淨值不結算：錯誤代號 / 列數', N'50011 / 0', CONCAT(@msg, N' / ', COUNT(*))
FROM dbo.daily_assets WHERE asset_date = '20270101';

-- 測試 12：12/29 又有人買，就不能回頭重算 12/28，舊結果要保留
EXEC dbo.usp_buy_fund 102, 2, '20261229', 990;                -- 990 ÷ 9.9 = 100 單位
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_daily_settle '20261228'; END TRY       -- 回頭重算
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;
INSERT INTO #result
SELECT 12, N'不能回頭重算：錯誤代號 / 舊總額', N'50012 / 58000.00', CONCAT(@msg, N' / ', SUM(total_asset))
FROM dbo.daily_assets WHERE asset_date = '20261228';

-- 測試 13：12/29 重跑，會用新的餘額和單位數：現金 5010 + 300×9.9 = 7980
EXEC dbo.usp_daily_settle '20261229';                         -- 重跑當天
INSERT INTO #result
SELECT 13, N'買完重算 12/29：現金 / 基金 / 總資產', N'5010.00 / 2970.00 / 7980.00',
       CONCAT(cash, N' / ', fund_value, N' / ', total_asset)
FROM dbo.daily_assets WHERE asset_date = '20261229' AND customer_id = 2;

-- 測試 14：失敗的都有留紀錄。測試 3、4、5、6、7、11、12，共 7 筆
INSERT INTO #result
SELECT 14, N'錯誤紀錄筆數 / 成功申購筆數', N'7 / 4',
       CONCAT((SELECT COUNT(*) FROM dbo.error_log), N' / ', (SELECT COUNT(*) FROM dbo.fund_orders));

-- 測試 15：正常的一天，批次要顯示「正常」，沒有抓到問題
DECLARE @batch_id INT;                                        -- 放這次的批次編號
EXEC dbo.usp_run_daily_batch '20261229', @batch_id OUTPUT;    -- 跑批次，並接回編號
INSERT INTO #result
SELECT 15, N'正常批次：狀態 / 客戶數 / 問題數', N'正常 / 2 / 0',
       CONCAT(status, N' / ', row_cnt, N' / ', (SELECT COUNT(*) FROM dbo.batch_issues WHERE batch_id = @batch_id))
FROM dbo.batch_log WHERE batch_id = @batch_id;

-- 測試 16：批次失敗也要留紀錄，不能靜悄悄
SET @msg = N'沒有出錯';
BEGIN TRY EXEC dbo.usp_run_daily_batch '20270101'; END TRY    -- 這天沒有淨值
BEGIN CATCH SET @msg = CONCAT(ERROR_NUMBER(), N''); END CATCH;
INSERT INTO #result
SELECT TOP (1) 16, N'批次失敗：錯誤代號 / 狀態 / 原因', N'50011 / 失敗 / 有基金缺當天淨值，不能結算',
       CONCAT(@msg, N' / ', status, N' / ', message)
FROM dbo.batch_log ORDER BY batch_id DESC;                    -- 最新一次

-- 測試 17：故意把持有單位改多 100，要抓到「單位數對不上」
UPDATE dbo.holdings SET units = units + 100 WHERE account_id = 101 AND fund_id = 1;  -- 弄壞
EXEC dbo.usp_run_daily_batch '20261229', @batch_id OUTPUT;    -- 跑批次
UPDATE dbo.holdings SET units = units - 100 WHERE account_id = 101 AND fund_id = 1;  -- 改回來
INSERT INTO #result
SELECT 17, N'單位數被改：狀態 / 抓到的檢查', N'有異常 / 單位數對帳',
       CONCAT((SELECT status FROM dbo.batch_log WHERE batch_id = @batch_id), N' / ', STRING_AGG(check_name, N'、'))
FROM dbo.batch_issues WHERE batch_id = @batch_id;

-- 測試 18：結算後有人改了總資產 1 元，再檢查一次要抓到
EXEC dbo.usp_run_daily_batch '20261229', @batch_id OUTPUT;    -- 先跑一次正常的
UPDATE dbo.daily_assets SET total_asset = total_asset + 1     -- 弄壞：多 1 元
WHERE asset_date = '20261229' AND customer_id = 1;
EXEC dbo.usp_check_batch @batch_id;                           -- 只重做檢查
INSERT INTO #result
SELECT 18, N'總資產被改 1 元：抓到的檢查', N'總資產對帳', STRING_AGG(check_name, N'、')
FROM dbo.batch_issues WHERE batch_id = @batch_id;

-- 測試 19：淨值 13 打成 130，要提醒
UPDATE dbo.fund_nav SET nav = 130 WHERE fund_id = 1 AND nav_date = '20261229';  -- 弄壞：小數點錯位
EXEC dbo.usp_run_daily_batch '20261229', @batch_id OUTPUT;    -- 跑批次
UPDATE dbo.fund_nav SET nav = 13 WHERE fund_id = 1 AND nav_date = '20261229';   -- 改回來
INSERT INTO #result
SELECT 19, N'淨值打錯：狀態 / 抓到的檢查', N'有異常 / 淨值波動',
       CONCAT((SELECT status FROM dbo.batch_log WHERE batch_id = @batch_id), N' / ', STRING_AGG(check_name, N'、'))
FROM dbo.batch_issues WHERE batch_id = @batch_id;

-- 測試 20：資料改好後重跑，要恢復正常，總額也要對
EXEC dbo.usp_run_daily_batch '20261229', @batch_id OUTPUT;    -- 重跑
INSERT INTO #result
SELECT 20, N'修好重跑：狀態 / 總額', N'正常 / 58580.00',
       CONCAT((SELECT status FROM dbo.batch_log WHERE batch_id = @batch_id), N' / ', SUM(total_asset))
FROM dbo.daily_assets WHERE asset_date = '20261229';

-- 測試 21、22：賺賠報表。王小明成本 15000、市值 1200×13；陳美玲成本 2990、市值 300×9.9
DROP TABLE IF EXISTS #profit;                                 -- 刪掉上次的
CREATE TABLE #profit (cust NVARCHAR(20), fund NVARCHAR(50), units DECIMAL(18,4), cost DECIMAL(18,2),
                      market_value DECIMAL(18,2), profit DECIMAL(18,2), pct DECIMAL(9,2));  -- 接報表用
INSERT INTO #profit EXEC dbo.usp_profit_report '20261229';    -- 把報表結果存進來
INSERT INTO #result
SELECT CASE cust WHEN N'王小明' THEN 21 ELSE 22 END,          -- 一人一項
       CONCAT(cust, N'：成本 / 市值 / 賺賠 / 報酬率'),
       CASE cust WHEN N'王小明' THEN N'15000.00 / 15600.00 / 600.00 / 4.00'
                 ELSE N'2990.00 / 2970.00 / -20.00 / -0.67' END,
       CONCAT(cost, N' / ', market_value, N' / ', profit, N' / ', pct)
FROM #profit;

-- 列出全部結果
SELECT test_no AS [編號], test_name AS [測試],                -- 編號和名稱
       expected AS [預期], actual AS [實際],                  -- 預期和實際
       CASE WHEN expected = actual THEN N'通過' ELSE N'失敗' END AS [結果]  -- 一樣就通過
FROM #result
ORDER BY test_no;                                             -- 照編號排
GO
