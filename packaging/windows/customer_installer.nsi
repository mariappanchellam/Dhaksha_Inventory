; Dhaksha Spares Request - Windows installer of the CUSTOMER application.
; Installs only the desktop user interface; it connects to the Dhaksha Inventory
; server whose address is asked during setup. Per-user install, no administrator rights.
;   makensis -DSRC=<folder with dhaksha_inventory.exe and Qt DLLs> -DVERSION=1.0.0 -DOUT=<setup.exe> customer_installer.nsi
;   silent:  DhakshaSparesRequest-Setup.exe /S /SERVER=http://192.168.1.10:8080
Unicode true
!include "MUI2.nsh"
!include "nsDialogs.nsh"
!include "FileFunc.nsh"

!ifndef VERSION
  !define VERSION "1.0.0"
!endif
!define APP "Dhaksha Spares Request"
!define REGKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\DhakshaSparesRequest"
!define SETTINGS "Software\Dhaksha\DhakshaInventory"   ; where the application keeps its settings

Name "${APP}"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\Dhaksha Spares Request"
InstallDirRegKey HKCU "${REGKEY}" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID lzma

Var ServerUrl
Var ServerField

!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "This installs the Dhaksha Spares Request application.$\r$\n$\r$\nWith it you sign in to the Dhaksha Inventory server, request spare parts for a service ticket and follow the status of your requests.$\r$\n$\r$\nYou need the server address from Dhaksha inventory."
!define MUI_FINISHPAGE_RUN "$INSTDIR\dhaksha_inventory.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Start Dhaksha Spares Request now"

!insertmacro MUI_PAGE_WELCOME
Page custom ServerPage ServerPageLeave
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ; keep an address entered earlier; /SERVER=... on the command line wins
  ReadRegStr $ServerUrl HKCU "${SETTINGS}" "serverUrl"
  ; (GetOptions cannot be used: it cuts the value at the "/" of "http://")
  ${GetParameters} $R0
  StrCpy $R1 ""
  StrLen $R2 $R0
  StrCpy $R3 0
  find:
    IntCmp $R3 $R2 parsed 0 parsed
    StrCpy $R4 $R0 8 $R3
    StrCmp $R4 "/SERVER=" found
    IntOp $R3 $R3 + 1
    Goto find
  found:
    IntOp $R3 $R3 + 8
    StrCpy $R1 $R0 "" $R3
    StrCpy $R5 0
  cut:
    StrCpy $R4 $R1 1 $R5
    StrCmp $R4 "" parsed
    StrCmp $R4 " " 0 next
    StrCpy $R1 $R1 $R5
    Goto parsed
  next:
    IntOp $R5 $R5 + 1
    Goto cut
  parsed:
  StrCmp $R1 "" +2
  StrCpy $ServerUrl $R1
  StrCmp $ServerUrl "" 0 +2
  StrCpy $ServerUrl "http://"
FunctionEnd

Function ServerPage
  !insertmacro MUI_HEADER_TEXT "Server address" "Where is the Dhaksha Inventory server?"
  nsDialogs::Create 1018
  Pop $0
  ${NSD_CreateLabel} 0 0 100% 36u "Enter the address you received from Dhaksha inventory, for example$\r$\nhttp://192.168.1.10:8080   or   https://inventory.example.com"
  Pop $0
  ${NSD_CreateText} 0 44u 100% 13u "$ServerUrl"
  Pop $ServerField
  ${NSD_CreateLabel} 0 66u 100% 30u "You can change it later on the sign-in screen of the application (field $\"Server address$\")."
  Pop $0
  nsDialogs::Show
FunctionEnd

Function ServerPageLeave
  ${NSD_GetText} $ServerField $ServerUrl
  StrCpy $0 $ServerUrl 4
  StrCmp $0 "http" +3
  MessageBox MB_ICONEXCLAMATION "The address must start with http:// or https://"
  Abort
FunctionEnd

Section "Install"
  nsExec::Exec 'taskkill /F /IM dhaksha_inventory.exe'
  Sleep 500
  SetOutPath "$INSTDIR"
  ; everything except the server parts
  File /r /x "dhaksha_server.exe" /x "web" /x "start_server.bat" /x "README_WINDOWS.txt" /x "Qt6HttpServer.dll" /x "Qt6Sql.dll" /x "Qt6WebSockets.dll" /x "sqldrivers" "${SRC}\*.*"

  StrCmp $ServerUrl "http://" +2
  WriteRegStr HKCU "${SETTINGS}" "serverUrl" "$ServerUrl"

  CreateShortCut "$SMPROGRAMS\${APP}.lnk" "$INSTDIR\dhaksha_inventory.exe"
  CreateShortCut "$DESKTOP\${APP}.lnk" "$INSTDIR\dhaksha_inventory.exe"

  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "${REGKEY}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${REGKEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${REGKEY}" "Publisher" "Dhaksha"
  WriteRegStr HKCU "${REGKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${REGKEY}" "DisplayIcon" "$INSTDIR\dhaksha_inventory.exe"
  WriteRegStr HKCU "${REGKEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegDWORD HKCU "${REGKEY}" "NoModify" 1
  WriteRegDWORD HKCU "${REGKEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  nsExec::Exec 'taskkill /F /IM dhaksha_inventory.exe'
  Sleep 500
  Delete "$SMPROGRAMS\${APP}.lnk"
  Delete "$DESKTOP\${APP}.lnk"
  DeleteRegKey HKCU "${REGKEY}"
  RMDir /r "$INSTDIR"
SectionEnd
