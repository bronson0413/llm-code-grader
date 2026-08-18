# 電腦重開機後，跑這支把資料庫叫起來
& "C:\pgsql\bin\pg_ctl.exe" -D "C:\pgsql\data" -l "C:\pgsql\log\server.log" -o "-p 5432" start