@ECHO OFF
:: Use this batch file instead of the winddk "build" command.
:: 
:: - Calls the winddk build command. Sets BUILD_ERRORLEVEL=1 if 
::   a build error is detected.
:: 

SET BUILD_ERRORLEVEL=0
SET OUTDIR=build\%1\%2\%3\
SET INTDIR=build\%2\%3\

:: These are normally set by make.cmd
IF NOT DEFINED PACKAGE_NAME SET PACKAGE_NAME=libusb
IF NOT DEFINED DRIVER_NAME SET DRIVER_NAME=libusb0

:: Use another SDK version than the one in the projects, if requested
SET KIT_PROPERTIES=
IF DEFINED KIT_TARGET_VERSION SET KIT_PROPERTIES=;WindowsTargetPlatformVersion=%KIT_TARGET_VERSION%

:: See setup_installed.bat
IF NOT DEFINED LIBUSB_USE_INSTALLED GOTO Build
IF /I "%1"=="libusb0" GOTO InstalledDriver
SET KIT_PROPERTIES=%KIT_PROPERTIES%;PlatformToolset=%INSTALLED_TOOLSET%
GOTO Build

:InstalledDriver
IF /I "%2"=="x86" (
	ECHO [WARNING] The installed WDK has no support for x86 drivers. Skipping %DRIVER_NAME%.sys
	GOTO :EOF
)
SET KIT_PROPERTIES=%KIT_PROPERTIES%;TargetVersion=Windows10
:: ExAllocatePoolWithTag is deprecated, but its replacement needs a newer Windows
SET "_OLD_CL_=%CL%"
SET "CL=%CL% /wd4996"

:Build

MSBuild ../projects/vs2019/libusb-win32.sln -m -t:%1 -p:IntDir=%~dp0%OUTDIR%;OutDir=%~dp0%INTDIR%;Configuration=%3;Platform=%2;BuildProjectReferences=false;PackageName=%PACKAGE_NAME%;DriverName=%DRIVER_NAME%%KIT_PROPERTIES%
IF %ERRORLEVEL% NEQ 0 SET BUILD_ERRORLEVEL=1
IF DEFINED LIBUSB_USE_INSTALLED IF /I "%1"=="libusb0" SET "CL=%_OLD_CL_%"
