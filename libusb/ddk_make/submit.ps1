# ooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo
# LIBUSB-WIN32 DRIVER SUBMISSION
# Peter Dons Tychsen [pdt@dontech.dk]
#
# Submits the driver CAB to Microsoft Hardware Dev Center for attestation
# signing, waits for the result and replaces the submitted files in the
# binary directory with the signed ones. Called by submit.bat.
# ooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $ProductName,   # also the driver name (DRIVER_NAME in make.cfg)

    [Parameter(Mandatory = $true)]
    [string] $CabPath,

    [Parameter(Mandatory = $true)]
    [string] $BinDir
)

$ErrorActionPreference = 'Stop'

foreach ($name in 'MS_HW_TENANT_ID', 'MS_HW_CLIENT_ID', 'MS_HW_CLIENT_SECRET') {
    if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) {
        throw "Missing required environment variable: $name"
    }
}

$cab = (Resolve-Path -LiteralPath $CabPath).Path
$bin = (Resolve-Path -LiteralPath $BinDir).Path
$apiBase = 'https://manage.devcenter.microsoft.com/v2.0/my/hardware'
$tokenUri = "https://login.microsoftonline.com/$env:MS_HW_TENANT_ID/oauth2/token"

function Get-AuthHeaders {
    $token = Invoke-RestMethod -Method Post -Uri $tokenUri -ContentType 'application/x-www-form-urlencoded' -Body @{
        grant_type    = 'client_credentials'
        client_id     = $env:MS_HW_CLIENT_ID
        client_secret = $env:MS_HW_CLIENT_SECRET
        resource      = 'https://manage.devcenter.microsoft.com'
    }
    return @{
        Authorization = "Bearer $($token.access_token)"
        Accept        = 'application/json'
    }
}

# Replace the submitted files with the signed ones. Microsoft returns every
# driver folder of the CAB (see libusb0.ddf.in) below 'drivers' in the archive.
# Nothing is replaced unless all files are present.
function Install-SignedFiles([string] $ZipPath) {
    $files = foreach ($config in 'Debug', 'Release') {
        "$config\$ProductName.inf"
        "$config\$ProductName.cat"
        "$config\x86\$ProductName.sys"
        "$config\x86\${ProductName}_x86.dll"
        foreach ($arch in 'amd64', 'arm64') {
            "$config\$arch\$ProductName.sys"
            "$config\$arch\$ProductName.dll"
        }
    }

    $extractDir = Join-Path (Split-Path -Parent $ZipPath) "$ProductName-signed"
    if (Test-Path -LiteralPath $extractDir) {
        Remove-Item -LiteralPath $extractDir -Recurse -Force
    }
    Expand-Archive -LiteralPath $ZipPath -DestinationPath $extractDir

    $signedDir = Join-Path $extractDir 'drivers'
    $missing = @($files | Where-Object { -not (Test-Path -LiteralPath (Join-Path $signedDir $_)) })
    if ($missing.Count -gt 0) {
        throw "Signed archive $ZipPath is missing: $($missing -join ', ')"
    }

    foreach ($file in $files) {
        Copy-Item -LiteralPath (Join-Path $signedDir $file) -Destination (Join-Path $bin $file) -Force
    }
    Remove-Item -LiteralPath $extractDir -Recurse -Force
    Write-Host "Placed $($files.Count) signed files in $bin"
}

$headers = Get-AuthHeaders
$productUri = "$apiBase/products"

# Every Windows 10/11 client signature (x86, x64, arm64): Microsoft's list of
# operating system codes (learn.microsoft.com, windows-hardware/drivers/dashboard/get-product-data)
# plus ARM64_RS5 and X64_26H1, which Partner Center also offers for this driver.
# Windows Server (WINDOWS_v100_SERVER_*) does not accept attested drivers, and
# older versions need HLK/HCK certification, so those codes are left out.
# TH1 (1507) is not offered by Partner Center: requesting it fails the commit.
$requestedSignatures = @(
    'WINDOWS_v100_TH2_FULL', 'WINDOWS_v100_X64_TH2_FULL',
    'WINDOWS_v100_RS1_FULL', 'WINDOWS_v100_X64_RS1_FULL',
    'WINDOWS_v100_RS2_FULL', 'WINDOWS_v100_X64_RS2_FULL',
    'WINDOWS_v100_RS3_FULL', 'WINDOWS_v100_X64_RS3_FULL', 'WINDOWS_v100_ARM64_RS3_FULL',
    'WINDOWS_v100_RS4_FULL', 'WINDOWS_v100_X64_RS4_FULL', 'WINDOWS_v100_ARM64_RS4_FULL',
    'WINDOWS_v100_RS5_FULL', 'WINDOWS_v100_X64_RS5_FULL', 'WINDOWS_v100_ARM64_RS5_FULL',
    'WINDOWS_v100_19H1_FULL', 'WINDOWS_v100_X64_19H1_FULL', 'WINDOWS_v100_ARM64_19H1_FULL',
    'WINDOWS_v100_VB_FULL', 'WINDOWS_v100_X64_VB_FULL', 'WINDOWS_v100_ARM64_VB_FULL',
    'WINDOWS_v100_X64_CO_FULL', 'WINDOWS_v100_ARM64_CO_FULL',
    'WINDOWS_v100_X64_NI_FULL', 'WINDOWS_v100_ARM64_NI_FULL',
    'WINDOWS_v100_X64_GE_FULL', 'WINDOWS_v100_ARM64_GE_FULL',
    'WINDOWS_v100_X64_25H2_FULL', 'WINDOWS_v100_ARM64_25H2_FULL',
    'WINDOWS_v100_X64_26H1_FULL', 'WINDOWS_v100_ARM64_26H1_FULL'
)

Write-Host "Creating product '$ProductName'..."
$product = Invoke-RestMethod -Method Post -Uri $productUri -Headers $headers -ContentType 'application/json' -Body (@{
    productName = $ProductName
    testHarness = 'attestation'
    announcementDate = [DateTime]::UtcNow.ToString('yyyy-MM-ddT00:00:00Z')
    deviceMetadataIds = @()
    firmwareVersion = '0'
    deviceType = 'external'
    isTestSign = $false
    isFlightSign = $false
    marketingNames = @()
    selectedProductTypes = @{ 'windows_v100' = 'Unclassified' }
    requestedSignatures = $requestedSignatures
    additionalAttributes = @{}
} | ConvertTo-Json -Depth 5)

$productId = $product.id
$submissionName = "$ProductName-$([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss'))"
$submissionUri = "$apiBase/products/$productId/submissions"

Write-Host "Creating submission '$submissionName'..."
$submission = Invoke-RestMethod -Method Post -Uri $submissionUri -Headers $headers -ContentType 'application/json' -Body (@{
    name = $submissionName
    type = 'initial'
} | ConvertTo-Json)

$package = @($submission.downloads.items) | Where-Object { $_.type -eq 'initialPackage' } | Select-Object -First 1
if ($null -eq $package -or [string]::IsNullOrWhiteSpace($package.url)) {
    throw 'Microsoft did not return an initialPackage upload URL.'
}

Write-Host "Uploading $cab..."
Invoke-WebRequest -Method Put -Uri $package.url -Headers @{ 'x-ms-blob-type' = 'BlockBlob' } -InFile $cab -ContentType 'application/octet-stream' | Out-Null

$commitUri = "$submissionUri/$($submission.id)/commit"
Write-Host "Committing submission $($submission.id)..."
Invoke-WebRequest -Method Post -Uri $commitUri -Headers $headers -ContentType 'application/json' -Body '' | Out-Null

$statusUri = "$submissionUri/$($submission.id)"
$maxAttempts = 240
for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
    Start-Sleep -Seconds 30
    # The access token expires after about an hour, so renew it every 30 minutes
    if ($attempt % 60 -eq 0) {
        $headers = Get-AuthHeaders
    }
    $status = Invoke-RestMethod -Method Get -Uri $statusUri -Headers $headers
    $commitStatus = [string]$status.commitStatus
    $workflowState = [string]$status.workflowStatus.state
    $workflowStep = [string]$status.workflowStatus.currentStep
    Write-Host "Status: commit=$commitStatus workflow=$workflowState step=$workflowStep"

    if ($commitStatus -ieq 'CommitFailed') {
        throw "Microsoft reported CommitFailed for submission $($submission.id)."
    }

    if ($workflowState -match '^(failed|error|aborted|cancelled)$') {
        throw "Microsoft reported workflow failure '$workflowState' at step '$workflowStep' for submission $($submission.id)."
    }

    # The signed package is downloadable once signing completes, but Microsoft
    # is not done until finalizeIngestion: a new submission before that fails
    # (commitFailed at packageInfoValidation), so wait for it.
    if ($workflowState -ieq 'completed' -and $workflowStep -ieq 'finalizeIngestion') {
        $signedPackage = @($status.downloads.items) | Where-Object { $_.type -eq 'signedPackage' } | Select-Object -First 1
        if ($null -eq $signedPackage -or [string]::IsNullOrWhiteSpace($signedPackage.url)) {
            Write-Host "Workflow completed, but signedPackage is not available yet; continuing to poll."
            continue
        }

        $signedZipPath = Join-Path (Split-Path -Parent $cab) "$ProductName-signed.zip"
        Write-Host "Downloading signed driver archive to $signedZipPath..."
        Invoke-WebRequest -Method Get -Uri $signedPackage.url -OutFile $signedZipPath
        Install-SignedFiles $signedZipPath
        Write-Host "Submission complete: product $productId, submission $($submission.id)"
        Write-Host "Signed driver archive saved to $signedZipPath"
        exit 0
    }
}

throw "Timed out waiting for submission $($submission.id) after $($maxAttempts * 30) seconds."
