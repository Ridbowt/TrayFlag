program RidbowtTrayFlag;

{$mode objfpc}{$H+}

{$DEFINE EMBEDDED_RESOURCES}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  {$IFDEF HASAMIGA}
  athreads,
  {$ENDIF}
  Interfaces, Forms, Ridbowt.TrayController, Ridbowt.About, Ridbowt.TrayMenu,
  Ridbowt.DarkControls, Ridbowt.Emoji, Ridbowt.Fonts, Ridbowt.HttpClient,
  Ridbowt.IpFetcher, Ridbowt.IpWorker, Ridbowt.GitHubReleaseChecker,
  Ridbowt.IdleDetector, Ridbowt.Autostart, Ridbowt.Resources,
  Ridbowt.Paths;

{$R *.res}
{$R RidbowtTrayFlagVersion.res}

{$IFDEF EMBEDDED_RESOURCES}
{$R build\embedded-resources\RidbowtTrayFlagResources.res}
{$ENDIF}

var
  Controller: TTrayController;

begin
  RequireDerivedFormResource := True;
  Application.Title:='Ridbowt Tray Flag';
  Application.Scaled:=True;
  Application.Initialize;

  // Initialize the resource system.
  {$IFDEF EMBEDDED_RESOURCES}
  InitializeResources(GetAppDirectory + 'resources', True);
  {$ELSE}
  InitializeResources(GetAppDirectory + 'resources', False);
  {$ENDIF}

  // Create the tray controller (initializes config, translator, icons, menu)
  Controller := TTrayController.Create;
  try
    Controller.Show;
    Application.Run;
  finally
    try
      Controller.Free;
    finally
      CleanupTemporaryResources;
    end;
  end;
end.
