unit Ridbowt.IpInfo;

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

const
  // Marker value meaning "no data / unknown"
  IP_UNKNOWN = 'N/A';

type
  // Full geo-IP data for a single lookup
  TIpGeoData = record
    Ip: string;          // External IP address
    CountryCode: string; // 2-letter ISO code, e.g. 'US'
    City: string;        // City name
    Isp: string;         // Raw ISP/organization name
    Asn: string;         // Autonomous System Number, e.g. 'AS209242'
    ErrorMsg: string;    // Empty string if lookup succeeded

    // Returns True when the lookup succeeded and produced a usable result
    function IsSuccess: Boolean;
    // Returns True when a non-empty, non-placeholder IP is present
    function HasIp: Boolean;
    // Resets all fields to empty
    procedure Clear;
  end;

implementation

{ TIpGeoData }

function TIpGeoData.IsSuccess: Boolean;
begin
  Result := (ErrorMsg = '') and HasIp;
end;

function TIpGeoData.HasIp: Boolean;
begin
  Result := (Ip <> '') and (Ip <> IP_UNKNOWN);
end;

procedure TIpGeoData.Clear;
begin
  Ip := '';
  CountryCode := '';
  City := '';
  Isp := '';
  Asn := '';
  ErrorMsg := '';
end;

end.
