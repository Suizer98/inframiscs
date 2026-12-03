# IIS Reverse Proxy Reference

This guide explains how a front-end IIS server publishes internal web applications and files under one public hostname. It covers the certificate and network path clients use, the three patterns in use, how to choose between them, how they are deployed, and how to verify them.

Names, hostnames, IP addresses, and paths are placeholders. Replace them with your own values.

## Topology

```
Client
  |  DNS: test.example.com  ->  public IP
  v
Edge firewall / NAT           forwards TCP 443 to the front VM
  |
  v
<front-vm>            IIS, certificate for test.example.com, ARR, URL Rewrite, YARP apps
  |  https://<backend-host>:<port-range>
  v
<backend-vm>          IIS, one site per application, bound to a port
  |
  v
<file-host>           Plain HTTP file server or IIS for release artifacts
```

- `test.example.com` is the only hostname clients use.
- `<front-vm>` terminates TLS for the public hostname with a certificate it holds.
- Each internal application listens on its own port on `<backend-vm>`. The front end chooses the port from the request path.
- Clients never see the backend hostnames, ports, or IP addresses.

## Certificate on the Front End

The front VM answers the TLS handshake, so it needs a certificate for the public hostname.

- The certificate's Subject Alternative Name (SAN) list must include `test.example.com`, or a wildcard such as `*.example.com` that covers it.
- It must be issued by a CA that clients trust, with the intermediate certificates installed on the server.
- The private key must be in the front VM's `LocalMachine\Personal` store.
- Renew before the expiry date. An expired certificate breaks every path on the site.

To install it:

1. Create a certificate request in IIS Manager on the front VM, so the private key stays on that VM.
2. Submit the request to your CA, then complete it in IIS with the signed certificate.
3. In IIS Manager, add an `https` binding to the site on port 443 with host name `test.example.com`. Select the certificate and tick Require Server Name Indication. SNI lets one IP serve several certificates.

The backend connections are separate. If a backend uses HTTPS, its certificate must match the hostname in the destination URL, and the front VM must trust the CA that issued it.

## Outside Access

Clients outside the network reach the front VM through the public path below.

1. DNS: a public record for `test.example.com` points to the public IP of the edge firewall or NAT.
2. Firewall or NAT: TCP 443 on the public IP is forwarded to the front VM's private address. Only the ports needed for published paths are opened.
3. IIS: the request arrives on 443 with the host name `test.example.com`. IIS matches it to the site binding and presents the certificate.
4. TLS: the client checks the certificate name and chain. If both pass, the connection continues.
5. Routing: IIS applies the path rules described below and forwards the request to the backend.

Notes:

- If the front VM has only a private address, outside clients cannot reach it without the public IP and forwarding rule above.
- Split DNS can be used when inside clients should resolve the same name to the private address.
- A load balancer or WAF in front of the front VM may terminate TLS instead. In that case the certificate belongs on that device, and the front VM receives plain HTTP or re-encrypted HTTPS.

## Requests Through the Front End

1. IIS on `<front-vm>` matches the request to the site by host header and port.
2. The request path is checked against each child application and each URL Rewrite rule.
3. A matching rule forwards the request to a backend. A matching application runs its own proxy logic.
4. The backend response is returned to the client. The address bar keeps the public hostname.

## Ways to Expose a Path

| Option | Use when | Runs as | Config location |
| --- | --- | --- | --- |
| A. URL Rewrite rule | One path maps to one backend URL, with no extra logic | Rule on the parent site | `web.config` or IIS Manager |
| B. YARP application | Several routes, header changes, or logging are needed | Separate IIS application with its own app pool | `appsettings.json` in the app |
| C. Virtual directory to a share | Static files on a network share | Virtual directory under the parent site | IIS Manager |

### Option A: URL Rewrite rule

Requires Application Request Routing (ARR) with proxying enabled on the server.

1. In IIS Manager, select the parent site and open URL Rewrite.
2. Choose Add Rule(s), then Blank Rule.
3. Set the following:
   - Name: a short name such as `<path>`
   - Requested URL: Matches the Pattern
   - Using: Regular Expressions
   - Pattern: `^<path>/?(.*)`
4. Under Action:
   - Action type: Rewrite
   - Rewrite URL: `http://<backend-host>:<port>/<backend-path>/{R:1}`
   - Append query string: checked
   - Stop processing of subsequent rules: checked
5. Apply, then test with a browser.

Notes:

- Use a specific pattern. A broad pattern such as `^api/` also matches the paths of child applications, because parent rules apply to them unless they are overridden.
- A pattern that starts with a scheme or host, such as `https://<public-domain>/...`, never matches. URL Rewrite matches only the path.
- Keep the default for preserving the Host header unless the backend needs the public hostname.

### Option B: YARP application

YARP (Yet Another Reverse Proxy) is a Microsoft library for ASP.NET Core. Routes and clusters are defined in configuration, not in IIS.

1. Build a YARP app from a template app. Change only the routes and clusters.

```json
"ReverseProxy": {
  "Routes": {
    "<route-name>": {
      "ClusterId": "<cluster-name>",
      "Match": { "Path": "/{**catch-all}" },
      "Transforms": [ { "PathPrefix": "/<backend-path>" } ]
    }
  },
  "Clusters": {
    "<cluster-name>": {
      "Destinations": {
        "destination1": { "Address": "http://<backend-host>:<port>" }
      }
    }
  }
}
```

2. Create an application under the parent site:
   - Alias: `<path>`
   - Application pool: a new pool dedicated to this app
   - Physical path: a folder such as `C:\inetpub\vhosts\proxy-<path>\CD`
3. Deploy the published output to that folder.
4. Check that the app pool identity can reach the backend.
5. Check whether `PathRemovePrefix` is needed. It depends on whether IIS strips the application path before the app sees the request. Test it after deploying.

Notes:

- Each YARP app is a separate deployment. Changing its routes means changing its `appsettings.json` and redeploying it.
- Keep secrets out of `appsettings.json`. Use secret variables in the release pipeline or a secrets store.

### Option C: Virtual directory to a share

Serves static files from a network path. No proxying is involved.

1. Confirm the share is readable from the front end:

```powershell
Test-Path \\<file-host>\<share>\<folder>
Get-ChildItem \\<file-host>\<share>\<folder> | Select-Object -First 5
```

2. In IIS Manager, add a virtual directory under the parent site:
   - Alias: `<path>`
   - Physical path: `\\<file-host>\<share>\<folder>`
   - Connect As: a specific account with read access to the share, unless the application pool identity already has it
3. Enable Directory Browsing on the virtual directory if a listing is wanted.
4. Check Request Filtering if large files are served. The default maximum request size can block downloads.

## Choosing an Option

- One path to one static backend: Option A.
- Path with logic, several routes, or per-app logging: Option B.
- Static files on a share: Option C.

## Deployment

Use a release pipeline for every YARP app.

- The first stage deploys to a development front end with IIS deploy tasks. These create or update the application, its app pool, and its files.
- Later stages can copy the packaged zip to an artifacts share. If so, the zip must be deployed to the front end by hand, and the IIS deploy steps stay disabled.
- Protect the QA and PROD stages with approvals.
- Keep release retention short, so old packages do not pile up on the artifacts share.

## Verification Checklist

Run these read-only checks on the front end:

```powershell
Get-ChildItem Cert:\LocalMachine\My | Format-List Subject,DnsNameList,Issuer,NotAfter
Test-NetConnection <backend-host> -Port <port>
C:\Windows\System32\inetsrv\appcmd.exe list site
C:\Windows\System32\inetsrv\appcmd.exe list app
C:\Windows\System32\inetsrv\appcmd.exe list vdir
C:\Windows\System32\inetsrv\appcmd.exe list config "<parent-site>" -section:system.webServer/rewrite/rules
```

From a client outside the network, test the public path:

```powershell
curl.exe -vI https://test.example.com/<path>/
```

The `curl` output shows the certificate subject, SAN, issuer, and expiry, and any error if the chain or name does not match.

Check the IIS log for the site on the front end. Enable these fields in IIS Manager if they are missing: `cs-host`, `c-ip`, `cs-username`, `sc-status`, `time-taken`.

- `c-ip` shows the caller's address. For requests through the proxy path it shows the front end's address.
- `cs-username` is `-` when no Windows identity is passed through.

## Security Notes

- Anyone who can reach the public hostname can reach every path without authentication, unless it is restricted. Decide per path whether it should be public.
- Directory listings expose file names. Enable them only when intended.
- Do not store passwords or keys in `appsettings.json`, `web.config`, or release definitions as plain text. Use secret variables or a secrets store.
- Review the release definitions for stored credentials on a regular schedule.
