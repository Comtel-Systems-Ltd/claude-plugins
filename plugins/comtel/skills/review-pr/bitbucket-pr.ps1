<#
.SYNOPSIS
  Reads, comments on, creates and updates Bitbucket Cloud pull requests.
.DESCRIPTION
  Reading and commenting need a token with read access to pull requests. Creating and
  updating need write access and a personal API token, so the author is a person.
  There is deliberately no merge, approve or decline action: a person does those in
  Bitbucket. Do not add one.
.EXAMPLE
  .\bitbucket-pr.ps1 setup                               # run in your own terminal
  .\bitbucket-pr.ps1 list
  .\bitbucket-pr.ps1 get -Id 12
  .\bitbucket-pr.ps1 comments -Id 12
  .\bitbucket-pr.ps1 comment -Id 12 -BodyFile C:\path\comment.md
  .\bitbucket-pr.ps1 create -Source fix/thing -Target develop -Title 'Title' -BodyFile C:\path\body.md [-Draft] [-DryRun]
  .\bitbucket-pr.ps1 update -Id 12 [-Title 'Title'] [-BodyFile C:\path\body.md] [-Draft | -Ready] [-DryRun]
#>
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('setup', 'list', 'get', 'comments', 'comment', 'create', 'update')]
    [string]$Action,
    [int]$Id,
    [string]$BodyFile,
    [string]$Source,
    [string]$Target,
    [string]$Title,
    [switch]$Draft,
    [switch]$Ready,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$credentialPath = Join-Path $env:LOCALAPPDATA 'Comtel\bitbucket-pr.xml'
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
    Write-Output 'NOT_CONFIGURED: no Bitbucket token is stored. The user can run /comtel:setup-pr to set one up.'
    exit 2
}
if ($Action -notin 'list', 'create' -and $Id -le 0) {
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

function Invoke-Bitbucket([string]$Uri, [string]$Method = 'Get', $Body, [switch]$Optional) {
    $request = @{ Uri = $Uri; Method = $Method; Headers = $headers }
    if ($Body) {
        $request.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 5))
        $request.ContentType = 'application/json; charset=utf-8'
    }
    try {
        Invoke-RestMethod @request
    }
    catch {
        if ($Optional) { return $null }
        $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { $_.Exception.Message }
        # Write-Output would be captured by the caller and lost on exit.
        [Console]::Out.WriteLine("FAILED: $Method $Uri returned $status")
        if ($_.ErrorDetails) { [Console]::Out.WriteLine($_.ErrorDetails.Message) }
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

function Read-Body {
    $text = [IO.File]::ReadAllText((Resolve-Path $BodyFile).Path, [Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($text)) { throw 'The body file is empty.' }
    $text
}

function Assert-Target([string]$Branch) {
    git show-ref --verify --quiet refs/remotes/origin/develop
    if ($LASTEXITCODE -eq 0 -and $Branch -in 'master', 'main') {
        throw "Refusing a pull request into '$Branch'. Use develop; releases and hotfixes go through the release process."
    }
}

function Assert-PersonalToken {
    if ($login.UserName -eq $accessTokenUser) {
        [Console]::Out.WriteLine('PERSONAL_TOKEN_REQUIRED: the stored token belongs to a repository or workspace, so the PR author would not be a person.')
        exit 3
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
        $created = Invoke-Bitbucket "$base/$Id/comments" 'Post' @{ content = @{ raw = (Read-Body) } }
        Write-Output "Posted: $($created.links.html.href)"
    }
    'create' {
        if (-not ($Source -and $Target -and $Title -and $BodyFile)) {
            throw 'create needs -Source, -Target, -Title and -BodyFile.'
        }
        Assert-Target $Target
        $body = @{
            title       = $Title
            description = Read-Body
            source      = @{ branch = @{ name = $Source } }
            destination = @{ branch = @{ name = $Target } }
            draft       = [bool]$Draft
        }
        if ($DryRun) { $body | ConvertTo-Json -Depth 5; break }
        Assert-PersonalToken
        $pr = Invoke-Bitbucket $base 'Post' $body

        # Bitbucket rejects a reviewer who is also the author, and the author is only known once the PR exists.
        $defaults = Invoke-Bitbucket ($base -replace 'pullrequests$', 'effective-default-reviewers?pagelen=100') -Optional
        $reviewers = @($defaults.values.user | Where-Object { $_ -and $_.uuid -ne $pr.author.uuid } | ForEach-Object { @{ uuid = $_.uuid } })
        $updated = $null
        if ($reviewers.Count -gt 0) {
            $body.reviewers = $reviewers
            $updated = Invoke-Bitbucket "$base/$($pr.id)" 'Put' $body -Optional
        }
        if ($updated) { $pr = $updated }
        else { Write-Output 'NO_REVIEWERS: none were added. Add them in Bitbucket.' }
        $pr | Select-PullRequest | Select-Object * -ExcludeProperty description | ConvertTo-Json
    }
    'update' {
        if ($Draft -and $Ready) { throw 'Use either -Draft or -Ready.' }
        $pr = Invoke-Bitbucket "$base/$Id"
        Assert-Target $pr.destination.branch.name
        $body = @{
            title       = if ($Title) { $Title } else { $pr.title }
            description = if ($BodyFile) { Read-Body } else { $pr.description }
            destination = @{ branch = @{ name = $pr.destination.branch.name } }
            reviewers   = @($pr.reviewers | Where-Object { $_ } | ForEach-Object { @{ uuid = $_.uuid } })
            draft       = if ($Draft) { $true } elseif ($Ready) { $false } else { [bool]$pr.draft }
        }
        if ($DryRun) { $body | ConvertTo-Json -Depth 5; break }
        Assert-PersonalToken
        Invoke-Bitbucket "$base/$Id" 'Put' $body | Select-PullRequest | Select-Object * -ExcludeProperty description | ConvertTo-Json
    }
}
