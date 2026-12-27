@ECHO OFF
:: Builds the unsigned release package. Also used by GitHub Actions.
:: The package is signed afterwards with sign_release.bat.
::
:: Usage: make_release.bat                       uses the EWDK [see make.cfg]
::        make_release.bat "winddk=installed"    uses the installed WDK
::
:: All arguments are passed on to make.cmd
SETLOCAL
IF "%~1"=="" GOTO Build
SET "_FIRST_ARG=%~1"
SETLOCAL ENABLEDELAYEDEXPANSION
ECHO(!_FIRST_ARG!| "%SystemRoot%\System32\findstr.exe" /L /C:"=" >NUL
IF ERRORLEVEL 1 (
	ECHO Invalid argument: !_FIRST_ARG!
	ECHO To sign a finished release, use sign_release.bat
	EXIT /B 1
)
ENDLOCAL

:Build
CALL "%~dp0make.cmd" dist %*
EXIT /B %ERRORLEVEL%
