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
