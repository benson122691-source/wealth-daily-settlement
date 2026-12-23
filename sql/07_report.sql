-- 07 報告：批次報告（今天正常嗎）和賺賠報表（客戶賺賠多少）
USE WealthDB;                                                 -- 切換資料庫
GO
CREATE OR ALTER PROCEDURE dbo.usp_batch_report                -- 建立「批次報告」SP
    @asset_date DATE                                          -- 要看哪一天
AS
BEGIN
    SET NOCOUNT ON;                                           -- 不顯示「幾個資料列受影響」
    DECLARE @batch_id INT;                                    -- 放批次編號
    SELECT @batch_id = MAX(batch_id)                          -- 同一天可能跑很多次，看最新的
    FROM dbo.batch_log WHERE asset_date = @asset_date;

    -- 第一張表：這次批次的總結
    SELECT b.asset_date AS [結算日], b.status AS [狀態], b.row_cnt AS [客戶數],
           (SELECT SUM(total_asset) FROM dbo.daily_assets     -- 所有客戶加起來
            WHERE asset_date = b.asset_date) AS [總資產合計],
           (SELECT COUNT(*) FROM dbo.batch_issues             -- 抓到幾個問題
            WHERE batch_id = b.batch_id) AS [問題數],
           b.start_time AS [開始], b.end_time AS [結束], b.message AS [失敗原因]
    FROM dbo.batch_log AS b
    WHERE b.batch_id = @batch_id;

    -- 第二張表：每個問題的內容，空的代表沒問題
    SELECT level_name AS [等級], check_name AS [檢查], detail AS [說明]
    FROM dbo.batch_issues
    WHERE batch_id = @batch_id
    ORDER BY issue_id;                                        -- 照發現的順序
END;
GO

-- 賺賠報表 SP：每位客戶、每支基金，到這天為止賺賠多少
CREATE OR ALTER PROCEDURE dbo.usp_profit_report               -- 建立「賺賠報表」SP
    @asset_date DATE                                          -- 要看到哪一天
AS
BEGIN
    SET NOCOUNT ON;                                           -- 不顯示「幾個資料列受影響」
    WITH bought AS (                                          -- 小表一：每位客戶、每支基金買了多少
        SELECT a.customer_id, o.fund_id,                      -- 客戶、基金
               SUM(o.amount) AS cost,                         -- 總共花多少錢，就是成本
               SUM(o.units) AS units                          -- 總共買到幾單位
        FROM dbo.fund_orders AS o                             -- 從申購紀錄
        JOIN dbo.accounts AS a ON a.account_id = o.account_id -- 找出是哪位客戶
        WHERE o.order_date <= @asset_date                     -- 只算這天以前買的
        GROUP BY a.customer_id, o.fund_id                     -- 每位客戶、每支基金一列
    ),
    valued AS (                                               -- 小表二：加上現在值多少錢
        SELECT b.customer_id, b.fund_id, b.cost, b.units,
               CAST(ROUND(b.units * n.nav, 2) AS DECIMAL(18,2)) AS market_value  -- 單位數 × 當天淨值
        FROM bought AS b
        LEFT JOIN dbo.fund_nav AS n                           -- 沒有淨值會顯示 NULL，不會整列消失
               ON n.fund_id = b.fund_id AND n.nav_date = @asset_date
    )
    SELECT c.cust_name AS [客戶], f.fund_name AS [基金],      -- 誰、哪支基金
           v.units AS [單位數], v.cost AS [成本],             -- 幾單位、花多少
           v.market_value AS [市值],                          -- 現在值多少
           v.market_value - v.cost AS [賺賠],                 -- 市值 - 成本，負的就是賠
           CAST((v.market_value - v.cost) * 100 / v.cost AS DECIMAL(9,2)) AS [報酬率%]  -- 賺賠 ÷ 成本
    FROM valued AS v
    JOIN dbo.customers AS c ON c.customer_id = v.customer_id  -- 接上姓名
    JOIN dbo.funds AS f ON f.fund_id = v.fund_id              -- 接上基金名稱
    ORDER BY c.customer_id, f.fund_id;
END;
GO
