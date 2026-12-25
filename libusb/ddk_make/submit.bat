@ECHO OFF
:: oooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo
:: LIBUSB-WIN32 DRIVER SUBMISSION
:: Peter Dons Tychsen [pdt@dontech.dk]
::
:: Submits the driver CAB to Microsoft Hardware Dev Center, waits for the
:: signing to complete and places the signed files in the binary directory.
::
:: Usage: submit.bat [cab file] [product name] [binary directory]
::
:: Credentials (Partner Center Azure AD application) are read from these
:: environment variables:
::   MS_HW_TENANT_ID, MS_HW_CLIENT_ID, MS_HW_CLIENT_SECRET
:: If they are not set, they are loaded from the batch file
:: %USERPROFILE%\ms_hw_credentials.bat (or MS_HW_CREDENTIALS_FILE).
:: NOTE: This is a public repository. Never store the credentials in it.
::
:: Exit codes: 0 = signed, 2 = CAB not found, 3 = no credentials,
::             other = submission failed
:: oooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo
SETLOCAL ENABLEEXTENSIONS DISABLEDELAYEDEXPANSION

SET "CAB_PATH=%~1"
SET "PRODUCT_NAME=%~2"
SET "BIN_DIR=%~3"
IF NOT DEFINED CAB_PATH SET "CAB_PATH=%~dp0packages\libusb0.cab"
IF NOT DEFINED PRODUCT_NAME SET "PRODUCT_NAME=libusb0"
IF NOT DEFINED BIN_DIR SET "BIN_DIR=%~dp0packages\bin"
:: A trailing backslash would escape the closing quote below
IF "%BIN_DIR:~-1%"=="\" SET "BIN_DIR=%BIN_DIR:~0,-1%"

IF NOT EXIST "%CAB_PATH%" (
	ECHO [Submit] CAB file not found: "%CAB_PATH%"
	EXIT /B 2
)

IF NOT DEFINED MS_HW_CREDENTIALS_FILE SET "MS_HW_CREDENTIALS_FILE=%USERPROFILE%\ms_hw_credentials.bat"
IF DEFINED MS_HW_TENANT_ID IF DEFINED MS_HW_CLIENT_ID IF DEFINED MS_HW_CLIENT_SECRET GOTO Submit
IF EXIST "%MS_HW_CREDENTIALS_FILE%" CALL "%MS_HW_CREDENTIALS_FILE%"
IF DEFINED MS_HW_TENANT_ID IF DEFINED MS_HW_CLIENT_ID IF DEFINED MS_HW_CLIENT_SECRET GOTO Submit
ECHO [Submit] No Hardware Dev Center credentials. Set MS_HW_TENANT_ID, MS_HW_CLIENT_ID
ECHO          and MS_HW_CLIENT_SECRET, or set them in "%MS_HW_CREDENTIALS_FILE%"
EXIT /B 3

:Submit
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0submit.ps1" -ProductName "%PRODUCT_NAME%" -CabPath "%CAB_PATH%" -BinDir "%BIN_DIR%"
EXIT /B %ERRORLEVEL%
