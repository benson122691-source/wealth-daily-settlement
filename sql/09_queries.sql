-- 09 查詢：只看資料，不會改任何東西，可以一直重跑
USE WealthDB;                                                 -- 切換資料庫
GO
-- 今日批次報告：第一張是總結，第二張是問題清單（空的代表沒問題）
EXEC dbo.usp_batch_report '20261229';                         -- 看 12/29
GO
-- 賺賠報表：每位客戶、每支基金賺賠多少
EXEC dbo.usp_profit_report '20261229';                        -- 看到 12/29
GO
-- 查詢 1：每支基金的淨值比前一天漲跌多少（LAG：拿上一列的值）
WITH nav_prev AS (                                            -- 先做一張小表
    SELECT fund_id, nav_date, nav,                            -- 基金、日期、淨值
           LAG(nav) OVER (                                    -- 拿上一列的淨值
               PARTITION BY fund_id                           -- 每支基金分開看
               ORDER BY nav_date                              -- 照日期排
           ) AS prev_nav
    FROM dbo.fund_nav                                         -- 從每日淨值表
)
SELECT f.fund_name, p.nav_date, p.nav, p.prev_nav,            -- 名稱、日期、今天、昨天
       p.nav - p.prev_nav AS nav_change,                      -- 漲跌多少
       CAST((p.nav - p.prev_nav) * 100.0 / p.prev_nav AS DECIMAL(9,2)) AS change_pct  -- 漲跌幾 %
FROM nav_prev AS p
JOIN dbo.funds AS f ON f.fund_id = p.fund_id                  -- 接上基金名稱
ORDER BY f.fund_id, p.nav_date;                               -- 第一天沒有前一天，會是 NULL
GO
-- 查詢 2：每支基金的最新淨值（ROW_NUMBER：每組排名，取第 1 名）
WITH ranked AS (                                              -- 先做一張小表
    SELECT fund_id, nav_date, nav,                            -- 基金、日期、淨值
           ROW_NUMBER() OVER (                                -- 編號 1、2、3…
               PARTITION BY fund_id                           -- 每支基金分開編
               ORDER BY nav_date DESC                         -- 日期最新的是 1
           ) AS rn
    FROM dbo.fund_nav                                         -- 從每日淨值表
)
SELECT f.fund_name, r.nav_date, r.nav                         -- 名稱、日期、淨值
FROM ranked AS r
JOIN dbo.funds AS f ON f.fund_id = r.fund_id                  -- 接上基金名稱
WHERE r.rn = 1                                                -- 只留最新一筆
ORDER BY f.fund_id;
GO
-- 查詢 3：每位客戶每天的總資產，跟前一天比
SELECT c.cust_name, d.asset_date, d.cash, d.fund_value, d.total_asset,  -- 姓名、日期、三個金額
       d.total_asset - LAG(d.total_asset) OVER (              -- 今天減前一天
           PARTITION BY d.customer_id                         -- 每位客戶分開看
           ORDER BY d.asset_date                              -- 照日期排
       ) AS asset_change
FROM dbo.daily_assets AS d                                    -- 從每日結算表
JOIN dbo.customers AS c ON c.customer_id = d.customer_id      -- 接上姓名
ORDER BY c.customer_id, d.asset_date;
GO
