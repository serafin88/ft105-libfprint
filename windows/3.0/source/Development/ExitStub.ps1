param([switch]$Install,[switch]$Uninstall,[switch]$Reinstall,[string]$PackageDirectory,[switch]$Confirm)
if(!$PSBoundParameters.ContainsKey($FTTestBranch)){throw 'Unexpected branch'}
exit ([int]$FTTestExit)
