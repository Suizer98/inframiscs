# Import the Active Directory module
Import-Module ActiveDirectory

# Import the Import-Excel module
Import-Module ImportExcel

# Define the path to the Excel file
$excelPath = "C:\temp\Users.xlsx"

# Read user details from the Excel file
$userDetails = Import-Excel -Path $excelPath

# Specify the group name
$groupName = "CONTOSO"

# Loop through user details and add users to the group
foreach ($userDetail in $userDetails) {
    $userSamAccountName = $userDetail.SamAccountName
    Add-ADGroupMember -Identity $groupName -Members $userSamAccountName
}

# Output status
Write-Host "Users added to the group '$groupName' successfully."