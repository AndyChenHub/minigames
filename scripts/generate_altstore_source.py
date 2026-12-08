#!/usr/bin/env python3
"""Generates AltStore / SideStore v2 source.json and a mobile GitHub Pages install portal
from GitHub Releases (or a local bootstrap version for initial previews)."""

from __future__ import annotations

import argparse
import html
import json
import os
import re
import shutil
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


BUNDLE_ID = "com.andychenhub.minigames"
APP_NAME = "Minigames"
DEVELOPER_NAME = "AndyChenHub"
TINT_COLOR = "#FFC138"


def fetch_github_releases(repo: str, token: str | None) -> list[dict[str, Any]]:
    url = f"https://api.github.com/repos/{repo}/releases?per_page=20"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "Minigames-AltStore-Generator",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            return data if isinstance(data, list) else []
    except urllib.error.URLError as exc:
        print(f"Warning: could not fetch releases from GitHub API ({exc}); falling back to provided release info.")
        return []


def parse_version_from_tag(tag: str) -> str:
    cleaned = re.sub(r"^v", "", tag.strip(), flags=re.IGNORECASE)
    core = cleaned.split("+", 1)[0].split("-", 1)[0]
    return core if re.match(r"^\d+(\.\d+)*$", core) else "1.0.0"


def parse_build_from_release(tag: str, body: str, fallback: int) -> str:
    for text in (tag, body):
        m = re.search(r"(?:build[\s#:-]*|\+)(\d+)", text or "", flags=re.IGNORECASE)
        if m:
            return m.group(1)
    parts = parse_version_from_tag(tag).split(".")
    if len(parts) >= 3 and parts[2].isdigit():
        return parts[2]
    return str(fallback)


def build_versions_list(
    releases: list[dict[str, Any]],
    fallback_version: str | None,
    fallback_build: str | None,
    fallback_ipa_url: str | None,
    fallback_ipa_size: int,
    fallback_notes: str,
) -> list[dict[str, Any]]:
    versions: list[dict[str, Any]] = []
    seen_versions: set[str] = set()

    for idx, rel in enumerate(releases):
        if rel.get("draft"):
            continue
        assets = rel.get("assets") or []
        # Prefer versioned .ipa over -latest.ipa
        ipa_assets = [a for a in assets if str(a.get("name", "")).lower().endswith(".ipa")]
        if not ipa_assets:
            continue
        preferred = next(
            (a for a in ipa_assets if "latest" not in str(a.get("name", "")).lower()),
            ipa_assets[0],
        )
        tag = str(rel.get("tag_name") or "v1.0.0")
        ver = parse_version_from_tag(tag)
        if ver in seen_versions:
            continue
        seen_versions.add(ver)

        body = (rel.get("body") or "Automated iOS build from GitHub Actions.").strip()
        published = rel.get("published_at") or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        build_ver = parse_build_from_release(tag, body, fallback=max(1, len(releases) - idx))

        versions.append(
            {
                "version": ver,
                "buildVersion": build_ver,
                "date": published,
                "localizedDescription": body[:1000],
                "downloadURL": preferred["browser_download_url"],
                "size": int(preferred.get("size") or 0),
                "minOSVersion": "17.0",
            }
        )

    # Ensure the freshly published release is always first even if GitHub API index lags by 1-2s
    if fallback_version and fallback_ipa_url and fallback_version not in seen_versions:
        versions.insert(
            0,
            {
                "version": fallback_version,
                "buildVersion": fallback_build or "1",
                "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "localizedDescription": fallback_notes[:1000],
                "downloadURL": fallback_ipa_url,
                "size": int(fallback_ipa_size),
                "minOSVersion": "17.0",
            },
        )

    return versions


def build_ota_manifest_plist(
    ipa_url: str,
    icon_url: str,
    bundle_id: str,
    version: str,
    title: str = APP_NAME,
) -> str:
    esc_ipa = html.escape(ipa_url, quote=True)
    esc_icon = html.escape(icon_url, quote=True)
    esc_bundle = html.escape(bundle_id, quote=True)
    esc_ver = html.escape(version, quote=True)
    esc_title = html.escape(title, quote=True)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>items</key>
  <array>
    <dict>
      <key>assets</key>
      <array>
        <dict>
          <key>kind</key>
          <string>software-package</string>
          <key>url</key>
          <string>{esc_ipa}</string>
        </dict>
        <dict>
          <key>kind</key>
          <string>display-image</string>
          <key>url</key>
          <string>{esc_icon}</string>
        </dict>
        <dict>
          <key>kind</key>
          <string>full-size-image</string>
          <key>url</key>
          <string>{esc_icon}</string>
        </dict>
      </array>
      <key>metadata</key>
      <dict>
        <key>bundle-identifier</key>
        <string>{esc_bundle}</string>
        <key>bundle-version</key>
        <string>{esc_ver}</string>
        <key>kind</key>
        <string>software</string>
        <key>title</key>
        <string>{esc_title}</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
"""


def build_source_json(
    repo: str,
    pages_url: str,
    source_url: str,
    icon_url: str,
    versions: list[dict[str, Any]],
    bundle_id: str = BUNDLE_ID,
    ota_manifest_url: str | None = None,
) -> dict[str, Any]:
    owner, name = repo.split("/", 1)

    latest = versions[0] if versions else {
        "version": "1.0.0",
        "buildVersion": "1",
        "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "localizedDescription": "Initial release with Wanted! custom-face multiplayer arcade.",
        "downloadURL": f"https://github.com/{repo}/releases/latest/download/Minigames-latest.ipa",
        "size": 0,
        "minOSVersion": "17.0",
    }

    versioned_icon_url = f"{icon_url}?v={latest['version']}"
    normalized_versions = [dict(v) for v in (versions if versions else [latest])]
    if ota_manifest_url and normalized_versions:
        normalized_versions[0]["otaManifestURL"] = ota_manifest_url

    app_entry: dict[str, Any] = {
        "name": APP_NAME,
        "bundleIdentifier": bundle_id,
        "developerName": DEVELOPER_NAME,
        "subtitle": "15 Party & Brain Training Minigames",
        "localizedDescription": (
            "Local zero-latency multiplayer party & brain-training minigames built natively for iOS with Mario, Luigi, Peach & Yoshi!\n\n"
            "• ARCADE CLASSICS — WANTED! (custom face cropping), TIMBER! (endless tree chop), and MATHLETICS (60s live math race).\n"
            "• LUMOSITY BRAIN GYM — Speed Match, Memory Matrix, Lost in Migration, Color Match, Chalkboard Challenge, and Ebb & Flow.\n"
            "• DS BRAIN AGE CLASSICS — Low to High, Head Count, Triangle Math, Connect Maze, Number Cruncher, and Time Lapse with 20–80 Brain Age stamps!\n"
            "• Direct P2P Wi-Fi / Bluetooth Multiplayer — Synchronized monotonic clocks, shared deterministic seeds & race-free scoring."
        ),
        "iconURL": versioned_icon_url,
        "tintColor": TINT_COLOR,
        "category": "games",
        "version": latest["version"],
        "versionDate": latest["date"],
        "versionDescription": latest["localizedDescription"],
        "downloadURL": latest["downloadURL"],
        "size": latest["size"],
        "versions": normalized_versions,
        "appPermissions": {
            "entitlements": [],
            "privacy": {
                "NSLocalNetworkUsageDescription": "Connect directly with nearby friends over local Wi-Fi for instant multiplayer.",
                "NSPhotoLibraryUsageDescription": "Choose photos so Minigames can automatically crop and normalize faces for Wanted!",
                "NSCameraUsageDescription": "Take a photo to add your face directly into Wanted!"
            },
        },
    }
    if ota_manifest_url:
        app_entry["otaManifestURL"] = ota_manifest_url

    return {
        "name": f"{APP_NAME} (GitHub Releases)",
        "identifier": f"com.{owner.lower()}.{name.lower()}.source",
        "subtitle": "Zero-latency P2P iOS party minigames with Wanted! custom face cropping",
        "description": "Official automated release feed for Minigames. Add this source once in FlareStore, SideStore, or AltStore to receive updates straight from GitHub.",
        "iconURL": versioned_icon_url,
        "headerURL": versioned_icon_url,
        "website": f"https://github.com/{repo}",
        "tintColor": TINT_COLOR,
        "sourceURL": source_url,
        "featuredApps": [bundle_id],
        "apps": [app_entry],
        "news": [
            {
                "title": f"{APP_NAME} v{latest['version']} Live",
                "identifier": f"release-{latest['version']}",
                "caption": "Auto-built and deployed straight from GitHub Actions.",
                "date": latest["date"],
                "tintColor": TINT_COLOR,
                "appID": bundle_id,
                "notify": True,
            }
        ],
    }


def render_portal_html(repo: str, source_json_url: str, source_data: dict[str, Any]) -> str:
    app = source_data["apps"][0]
    latest_version = html.escape(str(app["version"]))
    latest_notes = html.escape(str(app["versionDescription"])).replace("\n", "<br>")
    ipa_url = str(app["downloadURL"])

    encoded_source = urllib.parse.quote(source_json_url, safe="")
    encoded_ipa = urllib.parse.quote(ipa_url, safe="")

    sidestore_link = f"sidestore://source?url={encoded_source}"
    altstore_link = f"altstore://source?url={encoded_source}"
    trollstore_link = f"apple-magnifier://install?url={encoded_ipa}"
    releases_link = f"https://github.com/{repo}/releases"

    ota_manifest_url = app.get("otaManifestURL")
    ota_button_html = ""
    if ota_manifest_url:
        encoded_manifest = urllib.parse.quote(str(ota_manifest_url), safe="")
        itms_link = f"itms-services://?action=download-manifest&url={encoded_manifest}"
        ota_button_html = f"""
      <a class="btn btn-primary" href="{itms_link}">
        <div>
          Direct iOS Install (OTA)
          <small>Signed build • Downloads &amp; installs right onto your Home Screen</small>
        </div>
        <span class="pill">INSTALL</span>
      </a>
"""
    sidestore_btn_class = "btn btn-secondary" if ota_manifest_url else "btn btn-primary"

    size_bytes = int(app.get("size") or 0)
    size_label = f"{size_bytes / (1024 * 1024):.1f} MB" if size_bytes > 0 else "GitHub Release .IPA"

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>Minigames iOS — Install &amp; Auto-Update from GitHub</title>
  <meta name="theme-color" content="#0F1221" />
  <style>
    :root {{
      --bg1: #0E1120;
      --bg2: #070810;
      --card: rgba(255, 255, 255, 0.06);
      --border: rgba(255, 255, 255, 0.12);
      --gold1: #FFDA44;
      --gold2: #FF9428;
      --mint: #38E08F;
      --sky: #47ADFF;
      --coral: #FF5C3D;
      --text: #FFFFFF;
      --muted: rgba(255, 255, 255, 0.68);
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      min-height: 100vh;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Rounded", "Segoe UI", Roboto, sans-serif;
      color: var(--text);
      background: radial-gradient(circle at top center, #251B12 0%, var(--bg1) 38%, var(--bg2) 100%);
      display: flex;
      justify-content: center;
      padding: 28px 18px 48px;
    }}
    .wrap {{
      width: 100%;
      max-width: 520px;
      display: flex;
      flex-direction: column;
      gap: 18px;
    }}
    .hero {{
      background: var(--card);
      border: 1px solid rgba(255, 218, 68, 0.35);
      border-radius: 26px;
      padding: 26px 22px;
      text-align: center;
      backdrop-filter: blur(18px);
    }}
    .icon {{
      width: 104px;
      height: 104px;
      border-radius: 24px;
      box-shadow: 0 14px 36px rgba(0, 0, 0, 0.5);
      border: 2px solid rgba(255, 218, 68, 0.55);
    }}
    h1 {{
      margin: 14px 0 4px;
      font-size: 30px;
      letter-spacing: 1px;
    }}
    .badge {{
      display: inline-block;
      padding: 5px 12px;
      border-radius: 999px;
      background: rgba(255, 218, 68, 0.16);
      color: var(--gold1);
      font-weight: 800;
      font-size: 13px;
      margin-bottom: 10px;
    }}
    .sub {{
      margin: 0;
      color: var(--muted);
      font-size: 14px;
      line-height: 1.5;
    }}
    .card {{
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 22px;
      padding: 18px;
      display: flex;
      flex-direction: column;
      gap: 11px;
    }}
    .section-label {{
      font-size: 11px;
      font-weight: 800;
      letter-spacing: 1.4px;
      text-transform: uppercase;
      color: var(--muted);
    }}
    .btn {{
      display: flex;
      align-items: center;
      justify-content: space-between;
      text-decoration: none;
      padding: 14px 16px;
      border-radius: 15px;
      font-weight: 800;
      font-size: 15px;
      transition: transform 0.12s ease;
    }}
    .btn:active {{ transform: scale(0.98); }}
    .btn-primary {{
      background: linear-gradient(135deg, var(--gold1), var(--gold2));
      color: #160A02;
    }}
    .btn-secondary {{
      background: rgba(255, 255, 255, 0.08);
      color: var(--text);
      border: 1px solid rgba(255, 255, 255, 0.12);
    }}
    .btn small {{
      display: block;
      font-weight: 600;
      font-size: 12px;
      opacity: 0.78;
      margin-top: 2px;
    }}
    .pill {{
      font-size: 11px;
      font-weight: 900;
      padding: 4px 9px;
      border-radius: 999px;
      background: rgba(0, 0, 0, 0.2);
      white-space: nowrap;
    }}
    .url-box {{
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 12px;
      padding: 11px 12px;
      border-radius: 12px;
      background: rgba(0, 0, 0, 0.42);
      border: 1px solid var(--border);
      color: var(--gold1);
      word-break: break-all;
      cursor: pointer;
    }}
    .notes {{
      font-size: 14px;
      line-height: 1.55;
      color: rgba(255, 255, 255, 0.88);
    }}
    footer {{
      text-align: center;
      font-size: 12px;
      color: var(--muted);
    }}
    footer a {{ color: var(--gold1); text-decoration: none; }}
  </style>
</head>
<body>
  <main class="wrap">
    <section class="hero">
      <img class="icon" src="./icon.png" alt="Minigames App Icon" />
      <h1>MINIGAMES</h1>
      <div class="badge">v{latest_version} • iOS 17+ • {size_label}</div>
      <p class="sub">Zero-latency local P2P party minigames featuring <strong>WANTED!</strong> with automatic Apple Vision custom face cropping.</p>
    </section>

    <section class="card">
      <div class="section-label">1-Tap Install &amp; GitHub Auto-Updates</div>
{ota_button_html}
      <a class="{sidestore_btn_class}" href="{sidestore_link}">
        <div>
          Add to SideStore
          <small>Recommended • Wireless auto-updates straight from GitHub</small>
        </div>
        <span class="pill">OPEN</span>
      </a>

      <a class="btn btn-secondary" href="{altstore_link}">
        <div>
          Add to AltStore
          <small>Subscribes to source.json for automatic release updates</small>
        </div>
        <span class="pill" style="background: rgba(56,224,143,0.2); color: var(--mint);">ALTSTORE</span>
      </a>

      <a class="btn btn-secondary" href="{trollstore_link}">
        <div>
          Install via TrollStore
          <small>Direct permanent install straight from GitHub Release</small>
        </div>
        <span class="pill" style="background: rgba(255,92,61,0.2); color: var(--coral);">TROLLSTORE</span>
      </a>

      <a class="btn btn-secondary" href="{html.escape(ipa_url)}">
        <div>
          Download Latest .IPA
          <small>For LiveContainer, Sideloadly, or manual signing</small>
        </div>
        <span class="pill" style="background: rgba(71,173,255,0.2); color: var(--sky);">.IPA</span>
      </a>
    </section>

    <section class="card">
      <div class="section-label">Source Feed URL (Tap to Copy)</div>
      <div class="url-box" id="srcUrl" onclick="copySrc()">{html.escape(source_json_url)}</div>
    </section>

    <section class="card">
      <div class="section-label">Release Notes — v{latest_version}</div>
      <div class="notes">{latest_notes}</div>
    </section>

    <footer>
      Built automatically by GitHub Actions • <a href="{html.escape(releases_link)}">All GitHub Releases</a>
    </footer>
  </main>

  <script>
    function copySrc() {{
      const el = document.getElementById('srcUrl');
      const txt = el.textContent.trim();
      if (navigator.clipboard) {{
        navigator.clipboard.writeText(txt).then(() => {{
          const orig = txt;
          el.textContent = 'Copied! Paste into SideStore or AltStore Sources.';
          setTimeout(() => {{ el.textContent = orig; }}, 2000);
        }});
      }}
    }}
  </script>
</body>
</html>
"""


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate AltStore/SideStore source.json and GitHub Pages site")
    parser.add_argument("--repo", default="AndyChenHub/minigames", help="GitHub repository slug owner/name")
    parser.add_argument("--pages-url", default="", help="GitHub Pages base URL")
    parser.add_argument("--output-dir", default="docs", help="Output directory for source.json and index.html")
    parser.add_argument("--version", default=None, help="Fallback/newly released semantic version")
    parser.add_argument("--build", default=None, help="Fallback/newly released build number")
    parser.add_argument("--ipa-url", default=None, help="Direct download URL of newly published .ipa")
    parser.add_argument("--ipa-size", type=int, default=0, help="Size in bytes of newly published .ipa")
    parser.add_argument("--notes", default="Automated iOS build from GitHub Actions.", help="Fallback release notes")
    parser.add_argument("--bundle-id", default=BUNDLE_ID, help="Bundle identifier matching the built .ipa")
    parser.add_argument("--signed", action="store_true", help="Emit manifest.plist and otaManifestURL for signed OTA installs")
    parser.add_argument("--ota-manifest-url", default="", help="Public HTTPS URL where manifest.plist will be hosted")
    parser.add_argument("--offline", action="store_true", help="Skip GitHub API query (for local bootstrap/testing)")
    args = parser.parse_args()

    owner, repo_name = args.repo.split("/", 1)
    pages_url = args.pages_url or f"https://{owner.lower()}.github.io/{repo_name}"
    raw_base = f"https://raw.githubusercontent.com/{args.repo}/main/docs"
    source_url = f"{raw_base}/source.json"
    icon_url = f"{raw_base}/icon.png"
    ota_manifest_url = (args.ota_manifest_url or f"{raw_base}/manifest.plist") if args.signed else None

    releases: list[dict[str, Any]] = []
    if not args.offline:
        token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
        releases = fetch_github_releases(args.repo, token)

    versions = build_versions_list(
        releases=releases,
        fallback_version=args.version,
        fallback_build=args.build,
        fallback_ipa_url=args.ipa_url,
        fallback_ipa_size=args.ipa_size,
        fallback_notes=args.notes,
    )

    source_data = build_source_json(
        repo=args.repo,
        pages_url=pages_url,
        source_url=source_url,
        icon_url=icon_url,
        versions=versions,
        bundle_id=args.bundle_id,
        ota_manifest_url=ota_manifest_url,
    )
    portal_html = render_portal_html(repo=args.repo, source_json_url=source_url, source_data=source_data)

    out_dir = Path(args.output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    # Ensure icon.png exists in output_dir
    repo_root = Path(__file__).resolve().parent.parent
    src_icon = repo_root / "docs" / "icon.png"
    dst_icon = out_dir / "icon.png"
    if src_icon.exists() and src_icon.resolve() != dst_icon.resolve():
        shutil.copy2(src_icon, dst_icon)

    manifest_path = out_dir / "manifest.plist"
    if args.signed:
        latest_app = source_data["apps"][0]
        manifest_xml = build_ota_manifest_plist(
            ipa_url=str(latest_app["downloadURL"]),
            icon_url=str(latest_app["iconURL"]),
            bundle_id=args.bundle_id,
            version=str(latest_app["version"]),
            title=APP_NAME,
        )
        manifest_path.write_text(manifest_xml, encoding="utf-8")
    elif manifest_path.exists():
        manifest_path.unlink()

    (out_dir / "source.json").write_text(json.dumps(source_data, indent=2) + "\n", encoding="utf-8")
    (out_dir / "index.html").write_text(portal_html, encoding="utf-8")
    print(f"Wrote {out_dir / 'source.json'} and {out_dir / 'index.html'} ({len(versions)} release version(s), signed={args.signed}).")


if __name__ == "__main__":
    main()
