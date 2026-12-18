function dotfiles { & git "--git-dir=$env:USERPROFILE/.dotfiles" "--work-tree=$env:USERPROFILE" @args }

# nvim
$env:XDG_CONFIG_HOME = "$env:USERPROFILE\.config"
$env:XDG_DATA_HOME = "$env:USERPROFILE\.local\share"

# path
& {
	$nvim_comps = @(
		"$env:HOMEDRIVE\msys64\mingw64\bin" # for GDB (debugging)
		"$env:PROGRAMFILES\CMake\bin" # for telescope-fzf-native
		"$env:PROGRAMFILES\7-Zip" # for mason package manager
	)

	$comps = @(
		"$env:USERPROFILE\.local\bin"
		"$env:USERPROFILE\bin"
		"${env:ProgramFiles(x86)}\GnuWin32\bin"
		"$env:USERPROFILE\.dotnet\tools"
		"$env:USERPROFILE\.dotnet\tools\docfx"
	) + $nvim_comps

	foreach ($comp in $comps) {
		if (!$env:PATH.Contains(";$comp")) {
			$env:PATH += ";$comp"
		}
	}
}

# posh git
function PromptWriteSuffix {
	if (!$GitPromptValues.DollarQuestion) {
		"$($PSStyle.Foreground.FromConsoleColor([ConsoleColor]::Red))> "
	} else {
		'> '
	}
}

Import-Module posh-git
$GitPromptSettings.EnableFileStatus = $false
$GitPromptSettings.DefaultPromptAbbreviateHomeDirectory = $true
$GitPromptSettings.DefaultPromptAbbreviateGitDirectory = $true
$GitPromptSettings.BeforePath = "$env:USERNAME@$($env:COMPUTERNAME.ToLower()) "
$GitPromptSettings.BeforePath.ForegroundColor = [ConsoleColor]::Cyan
$GitPromptSettings.DefaultPromptPath.ForegroundColor = [ConsoleColor]::Blue
$GitPromptSettings.DefaultPromptSuffix = '$(PromptWriteSuffix)'

# color preferences
$PSStyle.FileInfo.Directory = "`e[36;1m"
$PSStyle.FileInfo.SymbolicLink = "`e[36;3m"

Set-PSReadLineOption -Colors @{
	Operator = [ConsoleColor]::White
	Parameter = [ConsoleColor]::White
}

# other configuration, functions, aliases, etc.

Set-PSReadLineOption -MaximumHistoryCount 5000
Set-PSReadLineOption -HistoryNoDuplicates

Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward

function which ($Command) {
	Get-Command -Name $Command -ErrorAction SilentlyContinue |
	Select-Object -ExpandProperty Path -ErrorAction SilentlyContinue
}

function path {
	$env:PATH -replace ';',"`n"
}

# use like `sh ls` or `sh "ls -l"`
function sh ($Command) {
	& "$env:PROGRAMFILES\Git\bin\sh.exe" --login -c "$Command"
}

# use like `With-Env "RUST_BACKTRACE" 1 "cargo run"`
function With-Env {
	Param($Variable, $Value, $Command)
@"
[Environment]::SetEnvironmentVariable("$Variable", "$Value")
Invoke-Expression "$Command"
"@ | pwsh -Command -
}

# use like `With-Envs @{RUST_BACKTRACE=1;CUSTOM_VAR="custom_value"} "cargo run"`
function With-Envs {
	Param([Hashtable] $EnvPairs, $Command)
	$SetEnvironment = $EnvPairs.GetEnumerator() | %{
		"[Environment]::SetEnvironmentVariable(`"{0}`", `"{1}`");" -f $_.Key, $_.Value
	}
@"
$SetEnvironment
Invoke-Expression "$Command"
"@ | pwsh -Command -
}

function .. { cd .. }
function ... { cd ..\.. }
function repos { cd $env:USERPROFILE\source\repos }
function browser { start https: }

Set-Alias ll ls
Set-Alias open start
if (!(which less) && which "$env:PROGRAMFILES\Git\usr\bin\less.exe") {
	Set-Alias less "$env:PROGRAMFILES\Git\usr\bin\less.exe"
}
if (which bat) { Set-Alias cat bat }
if (which nvim) {
	Set-Alias vim nvim
	$env:EDITOR = "nvim"
}
