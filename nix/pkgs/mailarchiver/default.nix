# MailArchiver — .NET email archival app built with buildDotnetModule.
{
  lib,
  buildDotnetModule,
  dotnetCorePackages,
  fetchFromGitHub,
}: let
  # renovate: datasource=github-releases depName=s1t5/mail-archiver versioning=loose
  version = "2612.1";
in
  buildDotnetModule {
    pname = "mail-archiver";
    inherit version;

    src = fetchFromGitHub {
      owner = "s1t5";
      repo = "mail-archiver";
      rev = version;
      sha256 = "1rmlwdh74wm5l5v3c5gfw3vrvhvg93blqf4hynfdjg0y9immrbzy";
    };

    # Prefer csproj over sln for reliability
    projectFile = "MailArchiver.csproj";

    nugetDeps = ./deps.json;

    dotnet-sdk = dotnetCorePackages.sdk_10_0;
    dotnet-runtime = dotnetCorePackages.aspnetcore_10_0;

    meta = with lib; {
      description = "Mail-Archiver: automated email archiving, search, export";
      homepage = "https://github.com/s1t5/mail-archiver";
      license = licenses.gpl3Only;
      platforms = platforms.linux;
    };
  }
