<#
.SYNOPSIS
  Reads Bitbucket Cloud pull requests and adds comments, using a token with only
  the read:pullrequest:bitbucket scope.
.EXAMPLE
  .\bitbucket-pr.ps1 setup                               # run in your own terminal
  .\bitbucket-pr.ps1 list
  .\bitbucket-pr.ps1 get -Id 12
  .\bitbucket-pr.ps1 comments -Id 12
  .\bitbucket-pr.ps1 comment -Id 12 -BodyFile C:\path\comment.md
#>
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('setup', 'list', 'get', 'comments', 'comment')]
    [string]$Action,
    [int]$Id,
    [string]$BodyFile
)

$ErrorActionPreference = 'Stop'
$credentialPath = Join-Path $env:LOCALAPPDATA 'Comtel\bitbucket-pr-read.xml'
$accessTokenUser = 'x-token-auth'

if ($Action -eq 'setup') {
    $email = (Read-Host 'Atlassian account email (leave blank for a repository or workspace access token)').Trim()
    if (-not $email) { $email = $accessTokenUser }
    $token = Read-Host 'Bitbucket API token (hidden)' -AsSecureString
    New-Item -ItemType Directory -Force -Path (Split-Path $credentialPath) | Out-Null
    # Export-Clixml encrypts the token so that only this Windows user on this machine can read it.
    New-Object System.Management.Automation.PSCredential($email, $token) | Export-Clixml -Path $credentialPath
    Write-Output "Saved to $credentialPath"
    exit 0
}

if (-not (Test-Path $credentialPath)) {
    Write-Output 'NOT_CONFIGURED: no Bitbucket token is stored. The user can run this script with "setup" in their own terminal.'
    exit 2
}
if ($Action -ne 'list' -and $Id -le 0) {
    throw "-Id is required for '$Action'."
}

$remote = git remote get-url origin
if ($remote -notmatch 'bitbucket\.org[:/](?<workspace>[\w.-]+)/(?<repo>[\w.-]+?)(\.git)?/?$') {
    throw 'The origin remote is not a Bitbucket Cloud repository.'
}
$base = "https://api.bitbucket.org/2.0/repositories/$($Matches.workspace)/$($Matches.repo)/pullrequests"

$login = (Import-Clixml -Path $credentialPath).GetNetworkCredential()
$secret = $login.Password.Trim()
if ($login.UserName -eq $accessTokenUser) {
    $authorization = "Bearer $secret"
}
else {
    $authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($login.UserName):$secret"))
}
$headers = @{ Authorization = $authorization; Accept = 'application/json' }
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Invoke-Bitbucket([string]$Uri, [string]$Method = 'Get', $Body) {
    $request = @{ Uri = $Uri; Method = $Method; Headers = $headers }
    if ($Body) {
        $request.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 5))
        $request.ContentType = 'application/json; charset=utf-8'
    }
    try {
        Invoke-RestMethod @request
    }
    catch {
        $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { $_.Exception.Message }
        # Write-Output would be captured by the caller and lost on exit.
        [Console]::Out.WriteLine("FAILED: $Method $Uri returned $status")
        exit 1
    }
}

function Get-AllPages([string]$Uri) {
    while ($Uri) {
        $page = Invoke-Bitbucket $Uri
        $page.values
        $Uri = $page.next
        if ($Uri -and -not $Uri.StartsWith('https://api.bitbucket.org/')) {
            throw 'Unexpected paging address.'
        }
    }
}

function Select-PullRequest {
    process {
        [pscustomobject]@{
            id           = $_.id
            title        = $_.title
            state        = $_.state
            draft        = $_.draft
            author       = $_.author.display_name
            source       = $_.source.branch.name
            sourceCommit = $_.source.commit.hash
            target       = $_.destination.branch.name
            updated      = $_.updated_on
            url          = $_.links.html.href
            description  = $_.description
        }
    }
}

switch ($Action) {
    'list' {
        $rows = @(Get-AllPages "${base}?state=OPEN&pagelen=50" | Select-PullRequest | Select-Object * -ExcludeProperty description)
        ConvertTo-Json -InputObject $rows
    }
    'get' {
        Invoke-Bitbucket "$base/$Id" | Select-PullRequest | ConvertTo-Json
    }
    'comments' {
        $rows = @(Get-AllPages "$base/$Id/comments?pagelen=100" | Where-Object { -not $_.deleted } | ForEach-Object {
            [pscustomobject]@{
                id = $_.id; author = $_.user.display_name; created = $_.created_on
                file = $_.inline.path; line = $_.inline.to; parent = $_.parent.id; text = $_.content.raw
            }
        })
        ConvertTo-Json -InputObject $rows
    }
    'comment' {
        $text = [IO.File]::ReadAllText((Resolve-Path $BodyFile).Path, [Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($text)) { throw 'The comment is empty.' }
        $created = Invoke-Bitbucket "$base/$Id/comments" 'Post' @{ content = @{ raw = $text } }
        Write-Output "Posted: $($created.links.html.href)"
    }
}
