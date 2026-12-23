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
