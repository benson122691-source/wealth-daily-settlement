-- 05 自動檢查 SP：結算完，自己檢查數字對不對，有問題就寫進 batch_issues
USE WealthDB;                                                 -- 切換資料庫
GO
CREATE OR ALTER PROCEDURE dbo.usp_check_batch                 -- 建立「自動檢查」SP
    @batch_id INT,                                            -- 檢查哪一次批次
    @limit_pct DECIMAL(9,2) = 5                               -- 淨值漲跌超過幾 % 要提醒，預設 5
AS
BEGIN
    SET NOCOUNT ON;                                           -- 不顯示「幾個資料列受影響」
    DECLARE @asset_date DATE;                                 -- 放結算日
    SELECT @asset_date = asset_date                           -- 從批次紀錄查是哪一天
    FROM dbo.batch_log WHERE batch_id = @batch_id;

    DELETE FROM dbo.batch_issues WHERE batch_id = @batch_id;  -- 先清掉這次的舊結果，重做不會重複

    -- 【檢查 1】單位數對帳：每筆申購加起來，應該等於目前持有
    WITH order_sum AS (                                       -- 小表：申購紀錄加總
        SELECT account_id, fund_id, SUM(units) AS units       -- 每個帳號、每支基金買過幾單位
        FROM dbo.fund_orders
        GROUP BY account_id, fund_id
    )
    INSERT INTO dbo.batch_issues (batch_id, level_name, check_name, detail)
    SELECT @batch_id, N'錯誤', N'單位數對帳',                 -- 兩邊不一樣就是錯誤
           CONCAT(N'帳號 ', ISNULL(h.account_id, o.account_id),  -- 哪個帳號
                  N'、基金 ', ISNULL(h.fund_id, o.fund_id),   -- 哪支基金
                  N'：持有 ', ISNULL(h.units, 0),             -- 持有表寫的
                  N'，申購紀錄加總 ', ISNULL(o.units, 0))     -- 紀錄算出來的
    FROM dbo.holdings AS h
    FULL JOIN order_sum AS o                                  -- 兩邊都保留，少一邊也抓得到
           ON o.account_id = h.account_id AND o.fund_id = h.fund_id
    WHERE ISNULL(h.units, 0) <> ISNULL(o.units, 0);           -- 只留對不上的

    -- 【檢查 2】總資產對帳：用另一種寫法重算一次，跟存進去的比
    WITH recalc AS (                                          -- 小表：每位客戶重算的總資產
        SELECT c.customer_id,
               ISNULL((SELECT SUM(a.balance)                  -- 現金
                       FROM dbo.accounts AS a
                       WHERE a.customer_id = c.customer_id), 0)
             + ROUND(ISNULL((SELECT SUM(h.units * n.nav)      -- 加上基金市值
                       FROM dbo.holdings AS h
                       JOIN dbo.accounts AS a ON a.account_id = h.account_id
                       JOIN dbo.fund_nav AS n ON n.fund_id = h.fund_id AND n.nav_date = @asset_date
                       WHERE a.customer_id = c.customer_id), 0), 2) AS total_asset
        FROM dbo.customers AS c
    )
    INSERT INTO dbo.batch_issues (batch_id, level_name, check_name, detail)
    SELECT @batch_id, N'錯誤', N'總資產對帳',                 -- 兩邊不一樣就是錯誤
           CONCAT(N'客戶 ', r.customer_id, N'：結算表 ',      -- 哪位客戶
                  ISNULL(CONVERT(NVARCHAR(30), d.total_asset), N'沒有資料'),  -- 存進去的
                  N'，重算 ', r.total_asset)                  -- 重算的
    FROM recalc AS r
    LEFT JOIN dbo.daily_assets AS d                           -- 接上結算表，漏算的會是 NULL
           ON d.customer_id = r.customer_id AND d.asset_date = @asset_date
    WHERE d.total_asset IS NULL                               -- 漏掉這位客戶
       OR d.total_asset <> r.total_asset                      -- 或總資產不一樣
       OR d.total_asset <> d.cash + d.fund_value;             -- 或現金加基金不等於總資產

    -- 【檢查 3】淨值波動：跟前一天差太多，可能是打錯
    WITH nav_prev AS (                                        -- 小表：每天的淨值和前一天的淨值
        SELECT fund_id, nav_date, nav,
               LAG(nav) OVER (PARTITION BY fund_id ORDER BY nav_date) AS prev_nav  -- 前一天的
        FROM dbo.fund_nav
    )
    INSERT INTO dbo.batch_issues (batch_id, level_name, check_name, detail)
    SELECT @batch_id, N'提醒', N'淨值波動',                   -- 不一定錯，所以是提醒
           CONCAT(N'基金 ', fund_id, N'：', prev_nav, N' 變成 ', nav,  -- 從多少變多少
                  N'，請確認是真的漲跌，還是淨值輸入錯誤')    -- 可能原因
    FROM nav_prev
    WHERE nav_date = @asset_date                              -- 只看結算這天
      AND ABS(nav - prev_nav) * 100 / prev_nav > @limit_pct;  -- 漲或跌超過上限
END;
GO
