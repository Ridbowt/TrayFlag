unit Ridbowt.Constants;

{$mode objfpc}{$H+}

interface

const
  { --- Branding --- }
  APP_TITLE = 'Ridbowt Tray Flag';  // Display name shown in UI
  APP_FILE  = 'RidbowtTrayFlag';    // Base name for .exe, .ini, mutex, shortcuts

  { --- Version --- }
  APP_VERSION      = '2.0.2';
  APP_RELEASE_DATE = '2026-12-18';

  { --- File names --- }
  UPDATER_EXE   = 'RidbowtTrayFlagUpdater.exe';
  MANIFEST_FILE = 'RidbowtTrayFlagVersion.txt';

  { --- Links --- }
  URL_GITHUB   = 'https://github.com/Ridbowt/TrayFlag';
  URL_TELEGRAM = 'https://t.me/trayflag';
  URL_MANIFEST = 'https://raw.githubusercontent.com/Ridbowt/TrayFlag/lazarus/RidbowtTrayFlagVersion.txt';
  URL_IPINFO_DASHBOARD = 'https://ipinfo.io/dashboard';

  FILE_INTER_LICENSE   = 'LICENSES\Inter\OFL.txt';
  FILE_TWEMOJI_LICENSE = 'LICENSES\Twemoji\LICENSE.txt';

  { --- Services and resources used (About window) --- }
  URL_IPIFY      = 'https://www.ipify.org';
  URL_IPINFO     = 'https://ipinfo.io';
  URL_GEOJS      = 'https://www.geojs.io';
  URL_APP_ICON = 'https://www.flaticon.com/free-icon/place_449970';
  URL_FLAG_ICONS = 'https://github.com/lipis/flag-icons';
  URL_SOUNDS     = 'https://pixabay.com/users/universfield-28281460/';

  { --- Single instance --- }
  MUTEX_NAME = 'RidbowtTrayFlag-Instance-Mutex-8E2E7A4E';

  { --- UI colors (HTML format; converted to TColor in Ridbowt.Themes) --- }
  COLOR_LINK_HTML = '#6CB6FF';

implementation

end.