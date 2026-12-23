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
