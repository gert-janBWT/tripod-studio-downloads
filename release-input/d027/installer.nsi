Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"
!include "StrFunc.nsh"
${StrStr}
Var UpdatePid
Var UpdateToken
Var UpdateBase
Var UpdateHandle
Var UpdateMode
!define APPNAME "BWT Studios Demolition"
!define LEGACYNAME "Tripod Studio Demolition"
!define REGKEY "Software\Better Work Together\Tripod Studio Demolition"
!define UNINSTALLKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioDemolition"
Name "${APPNAME} d.1.027"
OutFile "${OUTPUT}"
InstallDir "$LOCALAPPDATA\Programs\${LEGACYNAME}"
RequestExecutionLevel user
SetCompressor /SOLID zlib
BrandingText "Better Work Together — private Demolition test app"
VIProductVersion "0.1.27.0"
; Earlier installed updaters require these two exact compatibility strings.
VIAddVersionKey /LANG=1033 "ProductName" "${LEGACYNAME}"
!ifdef PATCH_DATA
 !ifndef LEGACY_BOOTSTRAP
  !define PACKAGE_KIND "Update"
 !else
  !define PACKAGE_KIND "Setup"
 !endif
!else
 !define PACKAGE_KIND "Setup"
!endif
VIAddVersionKey /LANG=1033 "FileDescription" "${LEGACYNAME} d.1.027 ${PACKAGE_KIND}"
VIAddVersionKey /LANG=1033 "CompanyName" "Better Work Together"
VIAddVersionKey /LANG=1033 "LegalCopyright" "Better Work Together"
VIAddVersionKey /LANG=1033 "FileVersion" "0.1.27.0"
VIAddVersionKey /LANG=1033 "ProductVersion" "d.1.027"
!define MUI_ICON "explosion.ico"
!define MUI_UNICON "explosion.ico"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "Install the separate Demolition test app with its explosion icon.$\r$\n$\r$\nThis installer is for the Demolition preview. Accounts in this test edition are local test accounts. Connect a .tripod-actions file to test the shared action register."
!define MUI_FINISHPAGE_RUN "$INSTDIR\${LEGACYNAME}.exe"
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipUpdatePage
!insertmacro MUI_PAGE_WELCOME
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipUpdatePage
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipUpdatePage
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "BWT Studios requires 64-bit Windows."
    Abort
  ${EndIf}
  SetShellVarContext current
  StrCpy $INSTDIR "$LOCALAPPDATA\Programs\${LEGACYNAME}"
  StrCpy $UpdateMode 0
  ${GetParameters} $R0
  ClearErrors
  ${GetOptions} $R0 "/UPDATEPID=" $UpdatePid
  ${IfNot} ${Errors}
    ${GetOptions} $R0 "/UPDATETOKEN=" $UpdateToken
    ${If} ${Errors}
      Abort
    ${EndIf}
    ; Only our numeric process id and random hex token are accepted as data.
    IntOp $0 $UpdatePid + 0
    ${If} $0 <= 0
      Abort
    ${EndIf}
    ${If} $0 != $UpdatePid
      Abort
    ${EndIf}
    StrLen $0 $UpdateToken
    ${If} $0 != 32
      Abort
    ${EndIf}
    StrCpy $1 0
    ${DoWhile} $1 < 32
      StrCpy $2 $UpdateToken 1 $1
      ${StrStr} $3 "0123456789abcdef" $2
      ${If} $3 == ""
        Abort
      ${EndIf}
      IntOp $1 $1 + 1
    ${Loop}
    StrCpy $UpdateBase "$EXEDIR\handoff-$UpdateToken"
    IfFileExists "$UpdateBase.cancel" 0 +2
      Abort
    ; Keep a handle to the original process, so PID reuse cannot affect the wait.
    System::Call 'kernel32::OpenProcess(i 0x100000, i 0, i $UpdatePid) p .r0'
    StrCpy $UpdateHandle $0
    ${If} $UpdateHandle == 0
      MessageBox MB_ICONSTOP "Studio could not be found. Keep Studio open and try the update again."
      Abort
    ${EndIf}
    ClearErrors
    FileOpen $0 "$UpdateBase.ready" w
    FileWrite $0 $UpdateToken
    FileClose $0
    ${If} ${Errors}
      System::Call 'kernel32::CloseHandle(p $UpdateHandle)'
      MessageBox MB_ICONSTOP "The installer could not confirm that it was ready. Studio will stay open."
      Abort
    ${EndIf}
    StrCpy $UpdateMode 1
    SetAutoClose true
  ${EndIf}
FunctionEnd

Function SkipUpdatePage
  ${If} $UpdateMode == 1
    Abort
  ${EndIf}
FunctionEnd

Function WaitForStudio
  ${If} $UpdateMode != 1
    Return
  ${EndIf}
  DetailPrint "Waiting for Studio to close..."
  StrCpy $R0 0
  update_wait:
    IfFileExists "$UpdateBase.cancel" update_cancelled
    IfFileExists "$UpdateBase.commit" 0 update_next
    System::Call 'kernel32::WaitForSingleObject(p $UpdateHandle, i 0) i .r1'
    ${If} $1 == 0
      System::Call 'kernel32::CloseHandle(p $UpdateHandle)'
      Return
    ${EndIf}
    ${If} $1 == -1
      Goto update_failed
    ${EndIf}
  update_next:
    Sleep 100
    IntOp $R0 $R0 + 1
    IntCmp $R0 6000 update_failed update_wait update_failed
  update_cancelled:
    System::Call 'kernel32::CloseHandle(p $UpdateHandle)'
    FileOpen $0 "$UpdateBase.result" w
    FileWrite $0 "Installation postponed. No files changed."
    FileClose $0
    Quit
  update_failed:
    System::Call 'kernel32::CloseHandle(p $UpdateHandle)'
    FileOpen $0 "$UpdateBase.result" w
    FileWrite $0 "Studio did not close in time. No files changed."
    FileClose $0
    MessageBox MB_ICONSTOP "Studio did not close in time. The update has not been installed. Please try again from Help."
    Quit
FunctionEnd

Function .onInstSuccess
  ${If} $UpdateMode == 1
    FileOpen $0 "$UpdateBase.result" w
    FileWrite $0 "Installed d.1.027."
    FileClose $0
    ClearErrors
    Exec '"$INSTDIR\${LEGACYNAME}.exe"'
    ${If} ${Errors}
      MessageBox MB_ICONINFORMATION "The update is installed. Please open BWT Studios Demolition from the Start menu."
    ${EndIf}
  ${EndIf}
FunctionEnd

Function .onInstFailed
  ${If} $UpdateMode == 1
    FileOpen $0 "$UpdateBase.result" w
    FileWrite $0 "Installation did not finish. Run Setup again to repair the application."
    FileClose $0
  ${EndIf}
FunctionEnd

!macro CheckClosed
  StrCpy $R8 0
  IfFileExists "$INSTDIR\App\${LEGACYNAME}.exe" 0 closed
  check_closed_retry:
  System::Call 'kernel32::CreateFileW(w "$INSTDIR\App\${LEGACYNAME}.exe", i 0x40000000, i 0, p 0, i 3, i 0, p 0) p .r0'
  ${If} $0 == -1
    ${If} $UpdateMode == 1
    ${AndIf} $R8 < 100
      ; Renderer processes can release the executable just after the main process.
      Sleep 100
      IntOp $R8 $R8 + 1
      Goto check_closed_retry
    ${EndIf}
    MessageBox MB_ICONSTOP "Close BWT Studios Demolition before continuing. Your diagrams will be kept."
    Abort
  ${EndIf}
  System::Call 'kernel32::CloseHandle(p r0)'
  closed:
!macroend

Section "Demolition test app (required)" Main
 SectionIn RO
 Call WaitForStudio
 !insertmacro CheckClosed
!ifdef PATCH_DATA
  InitPluginsDir
  SetOutPath "$PLUGINSDIR\patch"
  !ifdef NSIS_WIN32_MAKENSIS
    File /r "${PATCH_DATA}\*"
  !else
    File /r "${PATCH_DATA}/*"
  !endif
  DetailPrint "Applying the downloaded changes..."
  nsExec::ExecToStack /TIMEOUT=180000 '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\patch\apply-patch.ps1" -InstallRoot "$INSTDIR" -PatchRoot "$PLUGINSDIR\patch"'
  Pop $0
  Pop $1
  ${If} $0 != 0
    ${If} $UpdateMode == 1
      FileOpen $2 "$UpdateBase.result" w
      FileWrite $2 "Small update failed: $1"
      FileClose $2
    ${EndIf}
    MessageBox MB_ICONSTOP "The small update could not be installed. $1$\r$\nPlease reopen Demolition. The previous application files have been retained or restored; use the full Demolition installer if repair is needed."
    Abort
  ${EndIf}

!else
 SetOutPath "$INSTDIR"
 File "${PAYLOAD}/Tripod Studio Demolition.exe"
 SetOutPath "$INSTDIR\App"
 File /r "${PAYLOAD}/App/*"
!endif
 ; Register only the action-register format; never claim production diagrams.
 WriteRegStr HKCU "Software\Classes\TripodStudioDemolition.Actions" "" "Tripod action register"
 WriteRegStr HKCU "Software\Classes\TripodStudioDemolition.Actions\DefaultIcon" "" "$INSTDIR\${LEGACYNAME}.exe,0"
 WriteRegStr HKCU "Software\Classes\TripodStudioDemolition.Actions\shell\open\command" "" '$\"$INSTDIR\${LEGACYNAME}.exe$\" $\"%1$\"'
 WriteRegStr HKCU "Software\Classes\.tripod-actions\OpenWithProgids" "TripodStudioDemolition.Actions" ""
 ReadRegStr $0 HKCU "Software\Classes\.tripod-actions" ""
 ${If} $0 == ""
  WriteRegStr HKCU "Software\Classes\.tripod-actions" "" "TripodStudioDemolition.Actions"
 ${EndIf}
 System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)'
 WriteUninstaller "$INSTDIR\App\Uninstall.exe"
 WriteRegStr HKCU "${REGKEY}" "InstallDir" "$INSTDIR"
 WriteRegStr HKCU "${UNINSTALLKEY}" "DisplayName" "${APPNAME}"
 WriteRegStr HKCU "${UNINSTALLKEY}" "DisplayVersion" "d.1.027"
 WriteRegStr HKCU "${UNINSTALLKEY}" "Publisher" "Better Work Together"
 WriteRegStr HKCU "${UNINSTALLKEY}" "DisplayIcon" "$INSTDIR\${LEGACYNAME}.exe,0"
 WriteRegStr HKCU "${UNINSTALLKEY}" "InstallLocation" "$INSTDIR"
 WriteRegStr HKCU "${UNINSTALLKEY}" "UninstallString" '$\"$INSTDIR\App\Uninstall.exe$\"'
 WriteRegDWORD HKCU "${UNINSTALLKEY}" "NoModify" 1
 WriteRegDWORD HKCU "${UNINSTALLKEY}" "NoRepair" 1
 CreateDirectory "$SMPROGRAMS\${APPNAME}"
 CreateShortcut "$SMPROGRAMS\${APPNAME}\${APPNAME}.lnk" "$INSTDIR\${LEGACYNAME}.exe" "" "$INSTDIR\${LEGACYNAME}.exe"
 CreateShortcut "$SMPROGRAMS\${APPNAME}\Uninstall.lnk" "$INSTDIR\App\Uninstall.exe"
 CreateShortcut "$SMPROGRAMS\${APPNAME}\Test guide.lnk" "$INSTDIR\App\README.md"
 IfFileExists "$DESKTOP\${LEGACYNAME}.lnk" 0 migrate_start_menu
 CreateShortcut "$DESKTOP\${APPNAME}.lnk" "$INSTDIR\${LEGACYNAME}.exe" "" "$INSTDIR\${LEGACYNAME}.exe"
 Delete "$DESKTOP\${LEGACYNAME}.lnk"
 migrate_start_menu:
 Delete "$SMPROGRAMS\${LEGACYNAME}\${LEGACYNAME}.lnk"
 Delete "$SMPROGRAMS\${LEGACYNAME}\Uninstall.lnk"
 Delete "$SMPROGRAMS\${LEGACYNAME}\Test guide.lnk"
 RMDir "$SMPROGRAMS\${LEGACYNAME}"
SectionEnd
Section "Desktop shortcut" DesktopShortcut
 ${If} $UpdateMode == 1
  Goto shortcut_done
 ${EndIf}
 CreateShortcut "$DESKTOP\${APPNAME}.lnk" "$INSTDIR\${LEGACYNAME}.exe" "" "$INSTDIR\${LEGACYNAME}.exe"
 shortcut_done:
SectionEnd
Function un.onInit
 SetShellVarContext current
 GetFullPathName $INSTDIR "$INSTDIR\.."
 ReadRegStr $0 HKCU "${REGKEY}" "InstallDir"
 ${If} $0 != $INSTDIR
  MessageBox MB_ICONSTOP "This is not the registered Demolition installation. Run its Setup again before uninstalling."
  Abort
 ${EndIf}
 !insertmacro CheckClosed
FunctionEnd
Section "Uninstall"
 ReadRegStr $0 HKCU "Software\Classes\.tripod-actions" ""
 ${If} $0 == "TripodStudioDemolition.Actions"
  DeleteRegValue HKCU "Software\Classes\.tripod-actions" ""
 ${EndIf}
 DeleteRegValue HKCU "Software\Classes\.tripod-actions\OpenWithProgids" "TripodStudioDemolition.Actions"
 DeleteRegKey HKCU "Software\Classes\TripodStudioDemolition.Actions"
 Delete "$DESKTOP\${APPNAME}.lnk"
 Delete "$SMPROGRAMS\${APPNAME}\${APPNAME}.lnk"
 Delete "$SMPROGRAMS\${APPNAME}\Uninstall.lnk"
 Delete "$SMPROGRAMS\${APPNAME}\Test guide.lnk"
 RMDir "$SMPROGRAMS\${APPNAME}"
 DeleteRegKey HKCU "${UNINSTALLKEY}"
 DeleteRegKey HKCU "${REGKEY}"
 ; Only exact installed files; preserve diagrams and profile data.
 !include "${UNINSTALL_FILES}"
 Delete "$INSTDIR\App\Uninstall.exe"
 RMDir "$INSTDIR\App"
 RMDir "$INSTDIR"
 System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)'
SectionEnd
