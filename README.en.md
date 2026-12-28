# VPNBar

A native macOS menu bar app for tracking a VPN data plan. [简体中文](README.md)

https://github.com/user-attachments/assets/baaa674e-3a95-4550-8cf2-c10862c6f07d

![VPNBar with sample data](demo-en.png)

Choose Add subscription, paste a trusted HTTPS link, set the reset day, verify usage and save to Keychain.

## Local AI-assisted installation

On macOS 14+, give a Mac-capable assistant this instruction.

> Install https://github.com/TheaXin/VPNBar using Setup/AGENTS.md. Check installation and open the dashboard. Preserve existing settings. I will enter credentials and approve routing myself.

Or run `bash Setup/VPNBar.command` from the checkout. Add `--check` to validate without installing. The installer verifies a pinned release, checks local controller ports and installs under ~/Applications. Ad hoc signed, not notarized. Never share subscriptions or secrets in chat.

## Live connections and top apps

![Sample activity](activity-en.png)

The dashboard tries a single local controller automatically. Multiple candidates or authentication require manual setup. A saved port takes precedence. Open Proxy traffic → See all, or run `open build/VPNBar.app --args --monitor-only`. Enter the local Clash or Mihomo controller port (often 9090, distinct from the proxy port) and optional API secret. A subscription URL alone cannot supply connection details.

Start reads `GET /connections` on 127.0.0.1 every two seconds. Find checks the current port and 9090, 9091, 9097 and 9099 without credentials. Confirm the endpoint before entering a secret. Closing the monitor clears the session. Show top 3 is on by default and can be disabled. This retains the secret in memory until quit. Bars use all active proxy bytes as the denominator. Connection errors retry after five seconds. Authentication failures stop polling.

Top apps ranks active connections by lifetime bytes. Session adds observed changes after the first sample, including observed bytes for since-closed connections. Stopping, resetting and reconnecting establish a new baseline. Rates and shares combine upload and download, using decimal units. Use the search box to filter apps or destinations.

Proxy, direct and unknown routes are separate. For local Python relays, ≈ indicates an estimate from matching macOS loopback TCP peers, processes and unique sent byte counts. Short connections may be missed. Traffic bypassing the controller is invisible. Consult the provider for billing.

## Optional smart routing

![Smart routing](routing-en.png)

Load groups from a local Clash or Mihomo controller in Rule mode. Pick an existing selector with DIRECT and an available proxy target. Check the group scope before confirming. All traffic assigned to this group is affected. Keep AI routes in a separate group if they require a fixed proxy. The app never rewrites provider rules or system proxy settings.

Direct first selects DIRECT. Proxy first selects the chosen target. This does not retry each failed website. Auto checks https://1.1.1.1/cdn-cgi/trace on network changes and every ten minutes using a physical interface. CN selects the proxy. Other recognized exits, including HK, MO and TW, select DIRECT. An unknown result leaves the group unchanged. Roaming and tunnels may affect detection.

Closing this window leaves management active. Restore and stop returns to the original choice. Stop and keep leaves the client unchanged. On normal quit VPNBar attempts a restore. If another app changed the selection, review the client before continuing. After an interrupted session, reopen VPNBar, check the group and supply the secret again if required. Local preferences contain controller port and recovery metadata, never the controller secret.

Before uninstalling, stop routing, remove saved subscriptions in Settings, quit and trash VPNBar.app. Optionally remove the VPNBar data directory and clear preferences with `defaults delete io.github.theaxin.vpnbar`. There are no network extensions or launch agents.

## Get started

Requires macOS 14 or later. Extract the universal ZIP and move VPNBar to Applications. The local build uses an ad hoc signature and is not notarized. macOS may block it. To build from source, install Swift 6 and the command line tools, then run:

```sh
./build.sh
open build/VPNBar.app --args --demo --dashboard
```

Quit the demo before opening the app normally. If the menu bar is crowded, reopen VPNBar from Applications to show its dashboard in a window.

1. Click Set up a data source. Paste a trusted HTTPS subscription URL. Treat it like a password. Never post it in an issue.
2. Choose the monthly reset day in local time. Shorter months use the last available day. Expiration and renewal dates can differ.
3. Click Verify. Check the provider hostname and quota before saving. Use the gear to change or remove the subscription.

The provider must accept GET and return HTTP 200 with a finite quota in bytes:

```http
Subscription-Userinfo: upload=1073741824; download=2147483648; total=10737418240
```

This example uses 3 of 10 GB. VPNBar uses 1024³ bytes per displayed GB. It reads the headers, cancels the body and rejects redirects. A single proxy node or an unlimited plan is not supported.

## Reading the dashboard

The outer ring shows usage and the inner ring shows elapsed time. The menu bar can display remaining or used percentage. Green means usage is within the cumulative calendar-day budget. Orange means above budget. Red means at least 120% of budget or no data left.

Daily average divides usage by calendar days started. Daily allowance divides remaining data by days left, including today. Projected balance or overage assumes the current average continues. Early estimates may fluctuate. Stale data hides forecasts. A new cycle needs a fresh reading.

## Privacy

The app checks every ten minutes. Verification contacts your provider. Saving puts the URL in macOS Keychain. Removing it does not cancel your plan. Usage and timestamps stay in `~/Library/Application Support/VPNBar/state.json`. VPNBar does not install proxy profiles or change network settings.

The optional Suyun web source requires ego lite, ego-browser and an existing sign-in. Its reset day is the 17th in Hong Kong time. Switching to this source removes the saved subscription after confirmation.
