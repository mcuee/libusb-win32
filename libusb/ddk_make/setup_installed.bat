@ECHO OFF
:: Sets up a build with the Visual Studio and WDK that are installed on this
:: machine, instead of an EWDK.
:: Used by: make.cmd "arch=x64" "winddk=installed"
::
:: Current WDKs have dropped Windows 7 and x86 drivers. The x86 driver is
:: therefore skipped, and the x64 driver only supports Windows 10 and later.

SET "INSTALLED_VS="
SET "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
IF NOT EXIST "%VSWHERE%" GOTO NoVisualStudio
FOR /F "usebackq delims=" %%I IN (`CALL "%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) DO SET "INSTALLED_VS=%%I"
IF NOT DEFINED INSTALLED_VS GOTO NoVisualStudio
CALL "%INSTALLED_VS%\Common7\Tools\VsDevCmd.bat" -no_logo -arch=x86 -host_arch=x64
IF ERRORLEVEL 1 EXIT /B 1

:: The default toolset of the installed Visual Studio
SET "INSTALLED_TOOLSET="
IF "%VisualStudioVersion%"=="16.0" SET "INSTALLED_TOOLSET=v142"
IF "%VisualStudioVersion%"=="17.0" SET "INSTALLED_TOOLSET=v143"
IF "%VisualStudioVersion%"=="18.0" SET "INSTALLED_TOOLSET=v145"
IF NOT DEFINED INSTALLED_TOOLSET (
	ECHO [Installed] Visual Studio version "%VisualStudioVersion%" is not supported
	EXIT /B 1
)

:: The newest installed SDK that also has the driver headers of the WDK
SET "KIT_TARGET_VERSION="
FOR /F "delims=" %%I IN ('DIR /B /AD /ON "%WindowsSdkDir%Include\10.*" 2^>NUL') DO (
	IF EXIST "%WindowsSdkDir%Include\%%I\km\ntddk.h" IF EXIST "%WindowsSdkDir%Include\%%I\um\windows.h" SET "KIT_TARGET_VERSION=%%I"
)
IF NOT DEFINED KIT_TARGET_VERSION (
	ECHO [Installed] No Windows Driver Kit with a matching SDK found in "%WindowsSdkDir%"
	EXIT /B 1
)

:: Tools for the driver package that Visual Studio does not add to the path
FOR %%I IN ("%WindowsSdkDir%bin\%KIT_TARGET_VERSION%\x86" "%WindowsSdkDir%Tools\%KIT_TARGET_VERSION%\x64" "%WindowsSdkDir%Tools\x64") DO IF EXIST "%%~I\" CALL SET "PATH=%%PATH%%;%%~I"

SET "LIBUSB_USE_INSTALLED=true"
ECHO [Installed] using %INSTALLED_VS% [%INSTALLED_TOOLSET%] and WDK %KIT_TARGET_VERSION%
EXIT /B 0

:NoVisualStudio
ECHO [Installed] Visual Studio with the C++ build tools was not found
EXIT /B 1
