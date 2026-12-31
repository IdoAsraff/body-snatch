@echo off
rem Debug mode: 3 local windows (host + 2 clients), round starts automatically.
rem Optional: debug.bat --lag=75   (simulated 75 ms each way = 150 ms ping)
call "%~dp0play.bat" debug %1
