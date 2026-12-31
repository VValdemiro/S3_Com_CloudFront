# Replaces the "<!-- IMG name | caption -->" markers in README.md with the
# matching file in images/ (.png, .jpg or .jpeg). Safe to run more than once.
$root = $PSScriptRoot
$readme = Join-Path $root "README.md"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$text = [System.IO.File]::ReadAllText($readme, $utf8)

$markers = [regex]::Matches($text, '<!-- IMG (\S+) \| (.+?) -->')
foreach ($m in $markers) {
    $name = $m.Groups[1].Value
    $caption = $m.Groups[2].Value
    $file = Get-ChildItem (Join-Path $root "images") -File |
        Where-Object { $_.BaseName -eq $name -and $_.Extension -match '^\.(png|jpe?g)$' } |
        Select-Object -First 1
    if ($file) {
        $text = $text.Replace($m.Value, "![$caption](images/$($file.Name))")
        Write-Host "OK      $($file.Name)"
    } else {
        Write-Host "MISSING $name"
    }
}
[System.IO.File]::WriteAllText($readme, $text, $utf8)
