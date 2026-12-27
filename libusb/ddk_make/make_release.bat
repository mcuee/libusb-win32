@ECHO OFF
:: Signs a release that was built by GitHub Actions, and submits its drivers to
:: Microsoft [see sign_release.ps1]
::
:: Usage: make_release.bat 1.5.3
::        make_release.bat path\libusb-win32-unsigned-1.5.3.0.zip
SETLOCAL
IF "%~1"=="" (
	ECHO Usage: make_release.bat [version or unsigned package]
	ECHO Example: make_release.bat 1.5.3
	EXIT /B 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0sign_release.ps1" -CertFile "%~dp0release.cer" %*
EXIT /B %ERRORLEVEL%
