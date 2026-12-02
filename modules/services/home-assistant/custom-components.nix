# Home Assistant custom components (HACS-style)
# Extracted from default.nix for maintainability
{pkgs}: let
  haPython = pkgs.home-assistant.python3Packages;

  # Dyson cloud and device-credential client used by hass-dyson; not in nixpkgs.
  libdyson-rest = haPython.buildPythonPackage rec {
    pname = "libdyson-rest";
    version = "0.17.2";
    pyproject = true;
    src = pkgs.fetchPypi {
      pname = "libdyson_rest";
      inherit version;
      hash = "sha256-/chxl2UbEn14GQZD1Ebtpji3CfkuEDnpbDBwxShXcKc=";
    };
    build-system = with haPython; [setuptools wheel];
    dependencies = with haPython; [
      cryptography
      httpx
      typing-extensions
    ];
    pythonImportsCheck = ["libdyson_rest"];
  };
in [
  pkgs.home-assistant-custom-components.spook
  pkgs.home-assistant-custom-components.localtuya
  pkgs.home-assistant-custom-components.octopus_energy
  pkgs.home-assistant-custom-components.waste_collection_schedule
  pkgs.home-assistant-custom-components.uix
  # v1.4.0 fixes a login CSRF (GHSA-pf5x-j46r-h8g8) and adds the mobile
  # device-code page; nixpkgs has 1.2.1. Drop once nixpkgs reaches it.
  (pkgs.home-assistant-custom-components.auth_oidc.overridePythonAttrs (old: rec {
    version = "1.4.0";
    src = pkgs.fetchFromGitHub {
      owner = "christiaangoossens";
      repo = "hass-oidc-auth";
      tag = "v${version}";
      hash = "sha256-4Rr4v9vju8AEXqEB/J3O0hdcPqsHMhIOMUp0g6BHhE8=";
    };
    # The component installs as custom_components.auth_oidc; this is the one
    # test file upstream still imports as top-level auth_oidc.
    postPatch = ''
      substituteInPlace tests/test_hass_webserver.py \
        --replace-fail "from auth_oidc" "from custom_components.auth_oidc"
    '';
    nativeCheckInputs = old.nativeCheckInputs ++ [haPython.pytest-freezer];
    env =
      old.env
      // {
        npmDeps = pkgs.fetchNpmDeps {
          name = "auth_oidc-npm-deps";
          inherit src;
          hash = "sha256-1vRDQo72Ecd5Il/slNr/IsejUqcW3Qd8AYCduEsRfzU=";
        };
      };
  }))
  (pkgs.buildHomeAssistantComponent rec {
    owner = "AlexxIT";
    domain = "sonoff";
    version = "3.13.3";
    src = pkgs.fetchFromGitHub {
      owner = "AlexxIT";
      repo = "SonoffLAN";
      rev = "v${version}";
      sha256 = "sha256-W0IdhnEVLkElp5thBwhOvCEdETQQKgPgpgA0/wUbeoc=";
    };
  })
  # Maintained fork: the original CodeFoodPixels repo and the maximoei fork
  # (T2266 support) are both archived and break on HA 2026.9.
  (pkgs.buildHomeAssistantComponent rec {
    owner = "damacus";
    domain = "robovac";
    version = "2.6.0";
    src = pkgs.fetchFromGitHub {
      owner = "damacus";
      repo = "robovac";
      rev = "v${version}";
      sha256 = "sha256-k94IvvagrNnGY25+iPNPpQIAjebn6YYKOiCUz5rUlGI=";
    };
    propagatedBuildInputs = with haPython; [
      cryptography
      requests
    ];
  })
  (pkgs.buildHomeAssistantComponent rec {
    owner = "marq24";
    domain = "fordpass";
    version = "2026.11.9";
    src = pkgs.fetchFromGitHub {
      owner = "marq24";
      repo = "ha-fordpass";
      rev = version;
      sha256 = "sha256-c2r7sfxAJ58xO7C/tgnxokH9dd6icGdT/rq/SMdYboQ=";
    };
  })
  # Maintained successor to libdyson-wg/ha-dyson (dyson_local), which has been
  # inactive since 2025-08 and uses constants HA removes in 2027.8.
  (pkgs.buildHomeAssistantComponent rec {
    owner = "cmgrayb";
    domain = "hass_dyson";
    version = "0.40.0";
    src = pkgs.fetchFromGitHub {
      owner = "cmgrayb";
      repo = "hass-dyson";
      rev = "v${version}";
      hash = "sha256-W4Ue5bdge6LaWDyjGHpzW23Rj1KslpkCOf4+zeQfAuA=";
    };
    # The source root's Makefile is a developer setup (`pip3 install uv`),
    # which stdenv's buildPhase would run.
    dontBuild = true;
    propagatedBuildInputs = [
      libdyson-rest
      haPython.paho-mqtt
    ];
  })
  (pkgs.buildHomeAssistantComponent rec {
    owner = "gcobb321";
    domain = "icloud3";
    # 3.7.5-3.7.7 cannot sign in to Apple (SRP 503, no auth codes).
    # https://github.com/gcobb321/icloud3/issues/668
    version = "3.8.0";
    src = pkgs.fetchFromGitHub {
      owner = "gcobb321";
      repo = "icloud3";
      rev = "v${version}";
      hash = "sha256-TMXsgPlm212jNGFTKXrSqZZPwZFX0WFC7IT65xoDsnI=";
    };
    propagatedBuildInputs = with haPython; [
      srp
      fido2
      curl-cffi
    ];
  })
]
