-- 00 一次跑完：依序執行 01 到 09。注意：會清空 WealthDB 的資料，全部重建

-- 01 建表：可以重複執行，每次都會清空重建
IF DB_ID(N'WealthDB') IS NULL                                 -- 資料庫不存在
    CREATE DATABASE WealthDB;                                 -- 就建立一個
GO
USE WealthDB;                                                 -- 切換到這個資料庫
GO
DROP TABLE IF EXISTS dbo.batch_issues;                        -- 刪檢查結果
DROP TABLE IF EXISTS dbo.batch_log;                           -- 刪批次紀錄
DROP TABLE IF EXISTS dbo.error_log;                           -- 刪錯誤紀錄
DROP TABLE IF EXISTS dbo.daily_assets;                        -- 刪每日資產
DROP TABLE IF EXISTS dbo.fund_orders;                         -- 刪申購紀錄
DROP TABLE IF EXISTS dbo.holdings;                            -- 刪持有單位
DROP TABLE IF EXISTS dbo.fund_nav;                            -- 刪每日淨值
DROP TABLE IF EXISTS dbo.funds;                               -- 刪基金
DROP TABLE IF EXISTS dbo.accounts;                            -- 刪帳戶
DROP TABLE IF EXISTS dbo.customers;                           -- 最後刪客戶
GO
CREATE TABLE dbo.customers (                                  -- 客戶
    customer_id INT PRIMARY KEY,                              -- 客戶編號
    cust_name   NVARCHAR(20) NOT NULL                         -- 姓名
);
CREATE TABLE dbo.accounts (                                   -- 帳戶
    account_id  INT PRIMARY KEY,                              -- 帳號
    customer_id INT NOT NULL REFERENCES dbo.customers(customer_id),  -- 屬於哪個客戶
    balance     DECIMAL(18,2) NOT NULL CHECK (balance >= 0)   -- 現金餘額，不能是負的
);
CREATE TABLE dbo.funds (                                      -- 基金
    fund_id   INT PRIMARY KEY,                                -- 基金編號
    fund_name NVARCHAR(50) NOT NULL                           -- 基金名稱
);
CREATE TABLE dbo.fund_nav (                                   -- 每日淨值（一單位多少錢）
    fund_id  INT NOT NULL REFERENCES dbo.funds(fund_id),      -- 哪支基金
    nav_date DATE NOT NULL,                                   -- 哪一天
    nav      DECIMAL(12,4) NOT NULL CHECK (nav > 0),          -- 當天淨值
    PRIMARY KEY (fund_id, nav_date)                           -- 一支基金一天只有一個淨值
);
CREATE TABLE dbo.holdings (                                   -- 目前持有
    account_id INT NOT NULL REFERENCES dbo.accounts(account_id),  -- 哪個帳號
    fund_id    INT NOT NULL REFERENCES dbo.funds(fund_id),    -- 哪支基金
    units      DECIMAL(18,4) NOT NULL CHECK (units >= 0),     -- 持有幾單位
    PRIMARY KEY (account_id, fund_id)                         -- 同帳號同基金只有一列
);
CREATE TABLE dbo.fund_orders (                                -- 申購紀錄
    order_id   INT IDENTITY(1,1) PRIMARY KEY,                 -- 自動編號
    account_id INT NOT NULL REFERENCES dbo.accounts(account_id),  -- 哪個帳號
    fund_id    INT NOT NULL REFERENCES dbo.funds(fund_id),    -- 哪支基金
    order_date DATE NOT NULL,                                 -- 申購日
    amount     DECIMAL(18,2) NOT NULL,                        -- 花多少錢
    nav        DECIMAL(12,4) NOT NULL,                        -- 用哪個淨值算
    units      DECIMAL(18,4) NOT NULL                         -- 買到幾單位
);
CREATE TABLE dbo.daily_assets (                               -- 每日結算結果
    asset_date  DATE NOT NULL,                                -- 哪一天
    customer_id INT NOT NULL REFERENCES dbo.customers(customer_id),  -- 哪個客戶
    cash        DECIMAL(18,2) NOT NULL,                       -- 現金合計
    fund_value  DECIMAL(18,2) NOT NULL,                       -- 基金市值合計
    total_asset DECIMAL(18,2) NOT NULL,                       -- 總資產
    PRIMARY KEY (asset_date, customer_id)                     -- 同一天同客戶只有一列
);
CREATE TABLE dbo.error_log (                                  -- 錯誤紀錄
    log_id    INT IDENTITY(1,1) PRIMARY KEY,                  -- 自動編號
    proc_name NVARCHAR(100) NOT NULL,                         -- 哪支 SP
    error_msg NVARCHAR(4000) NOT NULL,                        -- 錯誤訊息
    log_time  DATETIME2 NOT NULL DEFAULT SYSDATETIME()        -- 發生時間
);
CREATE TABLE dbo.batch_log (                                  -- 批次紀錄：每跑一次結算就一列
    batch_id   INT IDENTITY(1,1) PRIMARY KEY,                 -- 自動編號
    asset_date DATE NOT NULL,                                 -- 結算哪一天
    start_time DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),   -- 開始時間
    end_time   DATETIME2(0) NULL,                             -- 結束時間，還沒跑完是 NULL
    status     NVARCHAR(10) NOT NULL DEFAULT N'執行中'        -- 目前狀態
        CHECK (status IN (N'執行中', N'正常', N'有異常', N'失敗')),  -- 只能是這四種
    row_cnt    INT NULL,                                      -- 算了幾位客戶
    message    NVARCHAR(4000) NULL                            -- 失敗原因
);
CREATE TABLE dbo.batch_issues (                               -- 檢查結果：抓到一個問題就一列
    issue_id   INT IDENTITY(1,1) PRIMARY KEY,                 -- 自動編號
    batch_id   INT NOT NULL REFERENCES dbo.batch_log(batch_id),  -- 哪一次批次
    level_name NVARCHAR(10) NOT NULL,                         -- 錯誤，或提醒
    check_name NVARCHAR(30) NOT NULL,                         -- 哪一項檢查
    detail     NVARCHAR(400) NOT NULL                         -- 哪裡不對
);
GO

-- 02 假資料：先跑 01，再跑這個
USE WealthDB;                                                 -- 切換資料庫
GO
INSERT INTO dbo.customers (customer_id, cust_name)            -- 客戶
VALUES (1, N'王小明'), (2, N'陳美玲');                        -- 兩位，都是虛構的
INSERT INTO dbo.accounts (account_id, customer_id, balance)   -- 帳戶
VALUES (101, 1, 50000), (102, 2, 8000);                       -- 王小明 5 萬，陳美玲 8 千
INSERT INTO dbo.funds (fund_id, fund_name)                    -- 基金
VALUES (1, N'範例全球股票基金'), (2, N'範例台灣債券基金');    -- 虛構名稱
INSERT INTO dbo.fund_nav (fund_id, nav_date, nav)             -- 每日淨值
VALUES (1, '20261228', 12.5000), (1, '20261229', 13.0000),    -- 基金 1 漲了
       (2, '20261228', 10.0000), (2, '20261229', 9.9000);     -- 基金 2 跌了
GO

-- 03 買基金 SP：檢查 → 算單位數 → 扣錢 → 加單位數 → 留紀錄，任何一步失敗就全部還原
USE WealthDB;                                                 -- 切換資料庫
GO
CREATE OR ALTER PROCEDURE dbo.usp_buy_fund                    -- 建立「買基金」SP，已存在就更新
    @account_id INT,                                          -- 哪個帳號
    @fund_id    INT,                                          -- 哪支基金
    @order_date DATE,                                         -- 哪一天
    @amount     DECIMAL(18,2),                                -- 花多少錢
    @units      DECIMAL(18,4) = NULL OUTPUT                   -- 回傳：這次買到幾單位
AS
BEGIN
    SET NOCOUNT ON;                                           -- 不顯示「幾個資料列受影響」
    SET XACT_ABORT ON;                                        -- 出錯時，交易不能只留一半
    DECLARE @nav DECIMAL(12,4);                               -- 放當天淨值
    SET @units = NULL;                                        -- 先清空，失敗時不會回傳舊數字
    BEGIN TRY
        -- 【1】檢查金額
        IF @amount IS NULL OR @amount <= 0                    -- 沒填，或不是正數
        BEGIN
            ;THROW 50001, N'金額必須大於 0', 1;               -- 丟出錯誤，跳到 CATCH
        END;

        -- 【2】查淨值，算單位數
        SELECT @nav = nav                                     -- 把淨值放進 @nav
        FROM dbo.fund_nav                                     -- 從每日淨值表
        WHERE fund_id = @fund_id                              -- 這支基金
          AND nav_date = @order_date;                         -- 這一天
        IF @nav IS NULL                                       -- 沒查到
        BEGIN
            ;THROW 50002, N'當天沒有淨值', 1;                 -- 丟出錯誤
        END;
        SET @units = ROUND(@amount / @nav, 4);                -- 金額 ÷ 淨值 = 單位數，取 4 位小數

        BEGIN TRANSACTION;                                    -- 交易開始：下面三步要嘛全做，要嘛全不做

        -- 【3】扣錢
        UPDATE dbo.accounts                                   -- 改帳戶表
        SET balance = balance - @amount                       -- 餘額減掉金額
        WHERE account_id = @account_id                        -- 這個帳號
          AND balance >= @amount;                             -- 而且餘額要夠
        IF @@ROWCOUNT = 0                                     -- 一列都沒改到
        BEGIN
            ;THROW 50003, N'餘額不足或帳號不存在', 1;         -- 丟出錯誤
        END;

        -- 【4】加單位數
        UPDATE dbo.holdings                                   -- 改持有表
        SET units = units + @units                            -- 加上這次買的
        WHERE account_id = @account_id                        -- 這個帳號
          AND fund_id = @fund_id;                             -- 這支基金
        IF @@ROWCOUNT = 0                                     -- 沒改到，代表第一次買
        BEGIN
            INSERT INTO dbo.holdings (account_id, fund_id, units)  -- 改成新增一列
            VALUES (@account_id, @fund_id, @units);           -- 帳號、基金、單位數
        END;

        -- 【5】留申購紀錄
        INSERT INTO dbo.fund_orders                           -- 新增到申購紀錄表
            (account_id, fund_id, order_date, amount, nav, units)
        VALUES
            (@account_id, @fund_id, @order_date, @amount, @nav, @units);

        -- 【6】全部成功才生效
        COMMIT TRANSACTION;                                   -- 正式存檔
    END TRY
    BEGIN CATCH                                               -- 上面任何一步出錯都會來這裡
        IF @@TRANCOUNT > 0                                    -- 還有沒結束的交易
            ROLLBACK TRANSACTION;                             -- 全部還原
        SET @units = NULL;                                    -- 沒買成，不回傳單位數
        INSERT INTO dbo.error_log (proc_name, error_msg)      -- 還原之後才寫錯誤紀錄
        VALUES (N'usp_buy_fund', ERROR_MESSAGE());            -- 哪支 SP、什麼錯
        THROW;                                                -- 把錯誤告訴呼叫的人
    END CATCH;
END;
GO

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

-- 06 每日批次 SP：把「記錄 → 結算 → 檢查 → 寫狀態」串起來，每天只要執行這一支
USE WealthDB;                                                 -- 切換資料庫
GO
CREATE OR ALTER PROCEDURE dbo.usp_run_daily_batch             -- 建立「每日批次」SP
    @asset_date DATE,                                         -- 要跑哪一天
    @batch_id   INT = NULL OUTPUT                             -- 回傳：這次的批次編號
AS
BEGIN
    SET NOCOUNT ON;                                           -- 不顯示「幾個資料列受影響」
    -- 【1】先記一筆「執行中」，就算後面當掉，也看得到有跑過
    INSERT INTO dbo.batch_log (asset_date) VALUES (@asset_date);  -- 開始時間和狀態會自動填
    SET @batch_id = SCOPE_IDENTITY();                         -- 拿到剛才的自動編號

    BEGIN TRY
        -- 【2】結算
        EXEC dbo.usp_daily_settle @asset_date;                -- 呼叫檔案 04 的 SP

        -- 【3】檢查
        EXEC dbo.usp_check_batch @batch_id;                   -- 呼叫檔案 05 的 SP

        -- 【4】寫下結果
        UPDATE dbo.batch_log                                  -- 更新剛才那一筆
        SET end_time = SYSDATETIME(),                         -- 結束時間
            row_cnt = (SELECT COUNT(*) FROM dbo.daily_assets  -- 算了幾位客戶
                       WHERE asset_date = @asset_date),
            status = CASE WHEN EXISTS (SELECT 1 FROM dbo.batch_issues  -- 有抓到問題嗎？
                                       WHERE batch_id = @batch_id)
                          THEN N'有異常' ELSE N'正常' END
        WHERE batch_id = @batch_id;                           -- 只改這一次的
    END TRY
    BEGIN CATCH                                               -- 結算或檢查出錯
        UPDATE dbo.batch_log                                  -- 把狀態改成失敗
        SET end_time = SYSDATETIME(), status = N'失敗', message = ERROR_MESSAGE()  -- 留下原因
        WHERE batch_id = @batch_id;
        THROW;                                                -- 再丟出去，讓排程工具也知道失敗
    END CATCH;
END;
GO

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
