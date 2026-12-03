# Internal Certificate Authority Reference

This guide explains how an internal certificate authority (CA) built on Active Directory Certificate Services (AD CS) issues and distributes certificates, how domain machines trust it, and where it fits with public certificates in a web setup.

Names, hostnames, and CA identifiers are placeholders. Replace them with your own values.

## What an Internal CA Is

An internal CA is a certificate authority that only your organization trusts. It signs certificates for internal servers, services, and users. Outside clients don't trust it, so public-facing names need a public CA.

## Components

- Root CA: the top of the trust chain. Its private key is kept offline or tightly controlled, and it signs the issuing CAs.
- Issuing CA: a subordinate CA that signs end-entity certificates for servers and users. Most day-to-day issuance comes from here.
- Certificate templates: rules that define who can request a certificate, which names are allowed, the lifetime, the key size, and the usages.
- Enrollment: the way a request becomes a certificate. Options are manual requests from IIS or MMC, autoenrollment for domain-joined machines, and web enrollment.
- Revocation: the CA publishes a certificate revocation list (CRL) and/or runs an Online Certificate Status Protocol (OCSP) responder so clients can check whether a certificate has been revoked.
- Active Directory: stores the CA configuration and publishes the root and issuing certificates for domain machines.

## How Trust Reaches Machines

1. The root certificate is placed in the trusted root store of each domain-joined machine, usually by Group Policy.
2. Issuing CA certificates are published and trusted the same way.
3. A server certificate issued by the internal CA is accepted without warnings on every domain machine.
4. Machines outside the domain, or public clients, do not have the root and show a certificate warning.

Check the trust stores on a machine with:

```powershell
Get-ChildItem Cert:\LocalMachine\Root, Cert:\LocalMachine\CA |
  Where-Object { $_.Subject -match '<ca-name>' } |
  Select-Object Subject, Issuer, NotAfter
```

## Issuing a Certificate

1. On the server, create a certificate request in IIS Manager or with `certreq`, so the private key stays on the server.
2. Submit the request to the issuing CA. Choose a template that allows the names and usages the server needs.
3. Complete the request on the server, which installs the certificate in `LocalMachine\Personal` with its private key.
4. Bind the certificate in IIS, or the service that uses it.

Check the chain and names on a server:

```powershell
Get-ChildItem Cert:\LocalMachine\My | Format-List Subject, DnsNameList, Issuer, NotAfter
```

## Internal CA and Public Certificates

Use each where it fits.

| Name type | Clients | Certificate source |
| --- | --- | --- |
| Public hostname for outside users | Anyone on the internet | Public CA, such as Let's Encrypt or a commercial CA |
| Internal-only hostnames | Domain machines only | Internal CA |
| Backend links between servers | Other servers on the network | Internal CA, or a self-signed certificate that the caller explicitly trusts |

## Checking an Endpoint

Read the certificate a server presents and whether this machine trusts it:

```powershell
$tcp = New-Object System.Net.Sockets.TcpClient('<host>', <port>)
$ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false, { param($s, $c, $ch, $e) $true })
$ssl.AuthenticateAsClient('<host>')
$leaf = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $ssl.RemoteCertificate
$chain = New-Object System.Security.Cryptography.X509Certificates.X509Chain
$chain.ChainPolicy.RevocationMode = 'NoCheck'
[void]$chain.Build($leaf)
"Subject: $($leaf.Subject)"
"Issuer:  $($leaf.Issuer)"
"Expires: $($leaf.NotAfter)"
"Status:  $(($chain.ChainStatus | ForEach-Object { $_.Status }) -join ', ')"
$ssl.Dispose(); $tcp.Close()
```

An empty status means the chain is trusted. `UntrustedRoot` means the issuer isn't in this machine's trust store. A self-signed certificate shows the same subject and issuer.

## Things to Watch

- Expired certificates break services without warning. Track `NotAfter` for every server certificate, and renew early.
- A self-signed certificate on a backend only works if each caller trusts it. Replacing the backend can break callers that trusted the old one.
- Expired or stale CA certificates in the trust store can remain after a CA change. Remove the ones no longer used.
- Restrict who can request certificates through the templates. A broad template can let a server get names it shouldn't.
- Keep the root CA offline or tightly controlled. Only the issuing CAs need to be online.
