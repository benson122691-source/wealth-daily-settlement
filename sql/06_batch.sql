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
