-- 04 每日結算 SP：算出每位客戶某一天的總資產，重跑也不會重複
USE WealthDB;                                                 -- 切換資料庫
GO
CREATE OR ALTER PROCEDURE dbo.usp_daily_settle                -- 建立「每日結算」SP，已存在就更新
    @asset_date DATE                                          -- 要結算哪一天
AS
BEGIN
    SET NOCOUNT ON;                                           -- 不顯示「幾個資料列受影響」
    SET XACT_ABORT ON;                                        -- 出錯時，交易不能只留一半
    BEGIN TRY
        -- 【1】檢查：有人持有的基金，當天一定要有淨值
        IF EXISTS (                                           -- 只要找到一筆就算有問題
            SELECT 1
            FROM dbo.holdings AS h                            -- 從持有表
            LEFT JOIN dbo.fund_nav AS n                       -- 接上淨值，沒有的會是 NULL
                   ON n.fund_id = h.fund_id                   -- 同一支基金
                  AND n.nav_date = @asset_date                -- 結算這一天
            WHERE h.units > 0                                 -- 真的有持有
              AND n.nav IS NULL                               -- 但是沒有淨值
        ) OR @asset_date IS NULL                              -- 或是沒填日期
        BEGIN
            ;THROW 50011, N'有基金缺當天淨值，不能結算', 1;   -- 寧可不算，也不要算錯
        END;

        -- 【2】檢查：這天之後如果已經有人買，就不能回頭重算
        IF EXISTS (SELECT 1 FROM dbo.fund_orders              -- 查申購紀錄
                   WHERE order_date > @asset_date)            -- 有沒有比結算日更晚的
        BEGIN
            ;THROW 50012, N'這天之後已有申購，不能回頭重算', 1;  -- 因為餘額和單位數已經變了
        END;

        BEGIN TRANSACTION;                                    -- 交易開始：刪除和新增要一起成功

        -- 【3】先刪掉這天的舊結果，所以重跑不會變兩份
        DELETE FROM dbo.daily_assets                          -- 刪每日資產
        WHERE asset_date = @asset_date;                       -- 只刪這一天

        -- 【4】分開加總現金和基金，再合起來存進去
        WITH cash_sum AS (                                    -- 小表一：每位客戶的現金
            SELECT customer_id,                               -- 客戶
                   SUM(balance) AS cash                       -- 所有帳戶的餘額加起來
            FROM dbo.accounts                                 -- 從帳戶表
            GROUP BY customer_id                              -- 每位客戶一列
        ),
        fund_sum AS (                                         -- 小表二：每位客戶的基金市值
            SELECT a.customer_id,                             -- 客戶
                   SUM(h.units * n.nav) AS fund_value         -- 單位數 × 當天淨值，再加總
            FROM dbo.holdings AS h                            -- 從持有表
            JOIN dbo.accounts AS a ON a.account_id = h.account_id  -- 找出是哪位客戶的帳戶
            JOIN dbo.fund_nav AS n ON n.fund_id = h.fund_id   -- 找出這支基金的淨值
                                  AND n.nav_date = @asset_date  -- 用結算這天的
            GROUP BY a.customer_id                            -- 每位客戶一列
        )
        INSERT INTO dbo.daily_assets                          -- 存進每日結算表
            (asset_date, customer_id, cash, fund_value, total_asset)
        SELECT @asset_date,                                   -- 結算日
               c.customer_id,                                 -- 客戶
               ISNULL(cs.cash, 0),                            -- 沒帳戶就當 0
               ROUND(ISNULL(fs.fund_value, 0), 2),            -- 沒買基金就當 0，取到分
               ISNULL(cs.cash, 0) + ROUND(ISNULL(fs.fund_value, 0), 2)  -- 現金 + 基金 = 總資產
        FROM dbo.customers AS c                               -- 從客戶表開始，每位客戶都要有
        LEFT JOIN cash_sum AS cs ON cs.customer_id = c.customer_id  -- 接上現金
        LEFT JOIN fund_sum AS fs ON fs.customer_id = c.customer_id; -- 接上基金市值

        -- 【5】全部成功才生效
        COMMIT TRANSACTION;                                   -- 正式存檔
    END TRY
    BEGIN CATCH                                               -- 上面任何一步出錯都會來這裡
        IF @@TRANCOUNT > 0                                    -- 還有沒結束的交易
            ROLLBACK TRANSACTION;                             -- 全部還原，舊結果也會回來
        INSERT INTO dbo.error_log (proc_name, error_msg)      -- 還原之後才寫錯誤紀錄
        VALUES (N'usp_daily_settle', ERROR_MESSAGE());        -- 哪支 SP、什麼錯
        THROW;                                                -- 把錯誤告訴呼叫的人
    END CATCH;
END;
GO
