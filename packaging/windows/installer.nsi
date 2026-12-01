; Dhaksha Inventory - Windows installer (NSIS).
;   makensis -DSRC=<folder with dhaksha_server.exe, DLLs, web\> -DVERSION=1.0.0 -DOUT=<setup.exe> installer.nsi
Unicode true
!include "MUI2.nsh"

!ifndef VERSION
  !define VERSION "1.0.0"
!endif
!define APP "Dhaksha Inventory"
!define REGKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\DhakshaInventory"
!define RUNKEY "Software\Microsoft\Windows\CurrentVersion\Run"

Name "${APP}"
OutFile "${OUT}"
InstallDir "$PROGRAMFILES64\Dhaksha Inventory"
InstallDirRegKey HKLM "${REGKEY}" "InstallLocation"
RequestExecutionLevel admin
SetCompressor /SOLID lzma
ShowInstDetails show

!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "This installs the Dhaksha Inventory server and its web site on this computer.$\r$\n$\r$\nCustomers and the inventory officer then use it from any web browser - nothing has to be installed on their computers.$\r$\n$\r$\nExisting data is kept when you update."
!define MUI_FINISHPAGE_RUN "$INSTDIR\start_server.bat"
!define MUI_FINISHPAGE_RUN_TEXT "Start the Dhaksha Inventory server now"
!define MUI_FINISHPAGE_SHOWREADME "$INSTDIR\README_WINDOWS.txt"
!define MUI_FINISHPAGE_SHOWREADME_TEXT "Show the first steps"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Dhaksha Inventory server and web site" SecMain
  SectionIn RO
  SetShellVarContext all
  ; stop a running server so its files can be replaced
  nsExec::Exec 'taskkill /F /IM dhaksha_server.exe'
  Sleep 800

  SetOutPath "$INSTDIR"
  File /r "${SRC}\*.*"
  File "start_server.bat"
  File "show_setup_code.bat"
  File "README_WINDOWS.txt"

  ; data folder that every Windows user of this PC may write to
  CreateDirectory "$APPDATA\DhakshaInventory"
  nsExec::Exec 'icacls "$APPDATA\DhakshaInventory" /grant *S-1-5-32-545:(OI)(CI)M'

  WriteINIStr "$INSTDIR\Open Dhaksha Inventory.url" "InternetShortcut" "URL" "http://localhost:8080"

  CreateDirectory "$SMPROGRAMS\${APP}"
  CreateShortCut "$SMPROGRAMS\${APP}\Start Dhaksha Inventory Server.lnk" "$INSTDIR\start_server.bat" "" "$INSTDIR\dhaksha_inventory.exe" 0
  CreateShortCut "$SMPROGRAMS\${APP}\Open Dhaksha Inventory.lnk" "$INSTDIR\Open Dhaksha Inventory.url" "" "$INSTDIR\dhaksha_inventory.exe" 0
  CreateShortCut "$SMPROGRAMS\${APP}\Show officer setup code.lnk" "$INSTDIR\show_setup_code.bat"
  CreateShortCut "$SMPROGRAMS\${APP}\First steps.lnk" "$INSTDIR\README_WINDOWS.txt"
  CreateShortCut "$SMPROGRAMS\${APP}\Uninstall.lnk" "$INSTDIR\uninstall.exe"

  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKLM "${REGKEY}" "DisplayName" "${APP}"
  WriteRegStr HKLM "${REGKEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${REGKEY}" "Publisher" "Dhaksha"
  WriteRegStr HKLM "${REGKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${REGKEY}" "DisplayIcon" "$INSTDIR\dhaksha_inventory.exe"
  WriteRegStr HKLM "${REGKEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegDWORD HKLM "${REGKEY}" "NoModify" 1
  WriteRegDWORD HKLM "${REGKEY}" "NoRepair" 1
SectionEnd

Section "Desktop shortcuts" SecDesktop
  SetShellVarContext all
  CreateShortCut "$DESKTOP\Start Dhaksha Inventory Server.lnk" "$INSTDIR\start_server.bat" "" "$INSTDIR\dhaksha_inventory.exe" 0
  CreateShortCut "$DESKTOP\Open Dhaksha Inventory.lnk" "$INSTDIR\Open Dhaksha Inventory.url" "" "$INSTDIR\dhaksha_inventory.exe" 0
SectionEnd

Section "Allow other computers to connect (Windows Firewall, port 8080)" SecFirewall
  nsExec::Exec 'netsh advfirewall firewall delete rule name="Dhaksha Inventory"'
  nsExec::Exec 'netsh advfirewall firewall add rule name="Dhaksha Inventory" dir=in action=allow program="$INSTDIR\dhaksha_server.exe" enable=yes profile=private,domain'
SectionEnd

Section /o "Start the server automatically when Windows starts" SecAutostart
  WriteRegStr HKLM "${RUNKEY}" "DhakshaInventory" 'cmd /c start "" /min "$INSTDIR\start_server.bat"'
SectionEnd

!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecMain} "The server program, the web site it publishes and the desktop version of the user interface."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop} "Shortcuts on the desktop to start the server and to open the web site."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecFirewall} "Lets customers on your network reach this computer. Without it the site only works on this PC."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecAutostart} "Starts the server (minimised) each time a user signs in to Windows."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  SetShellVarContext all
  nsExec::Exec 'taskkill /F /IM dhaksha_server.exe'
  Sleep 800
  nsExec::Exec 'netsh advfirewall firewall delete rule name="Dhaksha Inventory"'
  DeleteRegValue HKLM "${RUNKEY}" "DhakshaInventory"
  DeleteRegKey HKLM "${REGKEY}"
  Delete "$DESKTOP\Start Dhaksha Inventory Server.lnk"
  Delete "$DESKTOP\Open Dhaksha Inventory.lnk"
  RMDir /r "$SMPROGRAMS\${APP}"
  RMDir /r "$INSTDIR"
  ; The database in C:\ProgramData\DhakshaInventory is deliberately kept.
  IfSilent +2
  MessageBox MB_OK "Dhaksha Inventory was removed.$\r$\n$\r$\nYour data was kept in C:\ProgramData\DhakshaInventory. Delete that folder by hand only if you want to erase every request."
SectionEnd
