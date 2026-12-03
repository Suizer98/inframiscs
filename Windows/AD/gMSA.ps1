# Import the AD tools into the current session
Import-Module ActiveDirectory; 

# Get Domain Name
$DomainName = (Get-ADDomain).DNSRoot;

# Get admin credential to run scripts
Write-Output "Enter RunAs (Admin) credentials."
$pscred = Get-Credential;

[string]$ConfigJSON = "C:\Users\Administrator\Desktop\config.json";
# Load JSON Config File
$Config = ConvertFrom-Json -InputObject (Get-Content -Path "$ConfigJSON" -Raw);

# Get the server names 
[array]$ServerList = (($Config).Servers).ServerName
# Get gMSA names
$gMSANames = ((($Config).Accounts).Services).Where{$_.AccountType -eq "gMSA"};

ForEach ($Name in $gMSANames) {
      $Acct = $Name.Username;
      $AcctDNS = “"Acct.$DomainName"
      $gMSA_HostNames = $ServerList | ForEach-Object { Get-ADComputer -Identity $_ };
      # Create new gMSA
      New-ADServiceAccount -Name $Acct -DNSHostName $AcctDNS -PrincipalsAllowedToRetrieveManagedPassword $gMSA_HostNames;
      Write-Output "gMSA Created: $Acct";
      Set-ADServiceAccount -Identity $Acct -TrustedForDelegation $true;
        }