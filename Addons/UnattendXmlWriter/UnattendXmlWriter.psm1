#requires -Version 5.1
<#
.SYNOPSIS
    Creates Windows unattended-setup XML files for use with Optimize-Offline.

.DESCRIPTION
    New-OptimizeOfflineAnswerFile converts a structured PowerShell hashtable or
    JSON-derived object into an unattend.xml document. It writes the standard
    Microsoft unattend namespace, settings passes, component identity attributes,
    and nested setting elements.

    This is an XML writer, not a Windows Answer File schema validator. Validate
    generated answer files with Windows System Image Manager for the exact Windows
    image and architecture before deploying them.

.PARAMETER Definition
    A hashtable, ordered hashtable, or object returned by ConvertFrom-Json.
    The required shape is documented in Addons/UnattendXmlWriter/README.md.

.PARAMETER Path
    Destination path for the generated XML file. Its parent directory must exist.

.PARAMETER Force
    Allows an existing destination file to be replaced.

.OUTPUTS
    System.IO.FileInfo
#>

Set-StrictMode -Version 2.0

$script:UnattendNamespace = 'urn:schemas-microsoft-com:unattend'
$script:CanonicalPasses = [ordered]@{
    windowspe = 'windowsPE'
    offlineservicing = 'offlineServicing'
    generalize = 'generalize'
    specialize = 'specialize'
    auditsystem = 'auditSystem'
    audituser = 'auditUser'
    oobesystem = 'oobeSystem'
}
$script:AllowedArchitectures = @('amd64', 'x86', 'arm', 'arm64', 'neutral', 'wow64')

function ConvertTo-OOAnswerFileData {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$InputObject
    )

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $InputObject.Keys) {
            $copy[[string]$key] = ConvertTo-OOAnswerFileData -InputObject $InputObject[$key]
        }
        return $copy
    }

    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $copy = [ordered]@{}
        foreach ($property in $InputObject.PSObject.Properties) {
            $copy[$property.Name] = ConvertTo-OOAnswerFileData -InputObject $property.Value
        }
        return $copy
    }

    if ($InputObject -is [array]) {
        $items = New-Object 'System.Collections.Generic.List[object]'
        foreach ($item in $InputObject) {
            $items.Add((ConvertTo-OOAnswerFileData -InputObject $item))
        }
        return ,($items.ToArray())
    }

    return $InputObject
}

function Get-OORequiredString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Map,

        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    if (!$Map.Contains($Key)) {
        throw ('The answer-file definition is missing the required "{0}" value.' -f $Key)
    }

    if ($null -eq $Map[$Key]) {
        throw ('The answer-file definition value "{0}" cannot be null.' -f $Key)
    }

    $value = [string]$Map[$Key]
    if ([string]::IsNullOrWhiteSpace($value)) {
        throw ('The answer-file definition value "{0}" cannot be empty.' -f $Key)
    }

    return $value.Trim()
}

function ConvertTo-OOAnswerFileText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Value
    )

    if ($null -eq $Value) {
        throw 'An answer-file setting cannot have a null value. Omit the setting or provide an explicit value.'
    }

    if ($Value -is [string]) {
        return $Value
    }

    if ($Value -is [char]) {
        return $Value.ToString()
    }

    if ($Value -is [bool]) {
        return $Value.ToString().ToLowerInvariant()
    }

    if ($Value -is [datetime]) {
        return $Value.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    }

    if ($Value -is [IFormattable]) {
        return $Value.ToString($null, [Globalization.CultureInfo]::InvariantCulture)
    }

    throw ('Unsupported answer-file value type: {0}. Use strings, numbers, booleans, dates, arrays, or nested hashtables.' -f $Value.GetType().FullName)
}

function Add-OOAnswerFileValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Xml.XmlDocument]$Document,

        [Parameter(Mandatory = $true)]
        [System.Xml.XmlElement]$Parent,

        [Parameter(Mandatory = $true)]
        [string]$ElementName,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Value
    )

    try {
        [void][System.Xml.XmlConvert]::VerifyNCName($ElementName)
    }
    catch {
        throw ('"{0}" is not a valid XML element name. Use a valid XML name for every setting key.' -f $ElementName)
    }

    if ($null -eq $Value) {
        throw ('The setting "{0}" has a null value. Omit it or provide an explicit value.' -f $ElementName)
    }

    if ($Value -is [System.Collections.IDictionary]) {
        $element = $Document.CreateElement($ElementName, $script:UnattendNamespace)
        [void]$Parent.AppendChild($element)

        foreach ($key in $Value.Keys) {
            Add-OOAnswerFileValue -Document $Document -Parent $element -ElementName ([string]$key) -Value $Value[$key]
        }
        return
    }

    if ($Value -is [array]) {
        foreach ($item in $Value) {
            Add-OOAnswerFileValue -Document $Document -Parent $Parent -ElementName $ElementName -Value $item
        }
        return
    }

    $element = $Document.CreateElement($ElementName, $script:UnattendNamespace)
    $element.InnerText = ConvertTo-OOAnswerFileText -Value $Value
    [void]$Parent.AppendChild($element)
}

function New-OptimizeOfflineAnswerFile {
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Definition,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [switch]$Force
    )

    $data = ConvertTo-OOAnswerFileData -InputObject $Definition
    if ($data -isnot [System.Collections.IDictionary]) {
        throw 'Definition must be a hashtable, ordered hashtable, or object returned by ConvertFrom-Json.'
    }

    if (!$data.Contains('Settings')) {
        throw 'Definition must contain a Settings collection.'
    }

    $settingsPasses = @($data['Settings'])
    if ($settingsPasses.Count -eq 0) {
        throw 'Definition.Settings must contain at least one configuration pass.'
    }

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $parentPath = [System.IO.Path]::GetDirectoryName($fullPath)

    if (!(Test-Path -LiteralPath $parentPath -PathType Container)) {
        throw ('The destination directory does not exist: {0}' -f $parentPath)
    }

    if (Test-Path -LiteralPath $fullPath) {
        if ((Get-Item -LiteralPath $fullPath).PSIsContainer) {
            throw ('The destination path is a directory, not a file: {0}' -f $fullPath)
        }
        if (!$Force.IsPresent) {
            throw ('The destination file already exists. Use -Force to replace it: {0}' -f $fullPath)
        }
    }

    $document = New-Object System.Xml.XmlDocument
    $document.PreserveWhitespace = $false

    $declaration = $document.CreateXmlDeclaration('1.0', 'utf-8', $null)
    [void]$document.AppendChild($declaration)

    $root = $document.CreateElement('unattend', $script:UnattendNamespace)
    [void]$document.AppendChild($root)

    foreach ($passDefinition in $settingsPasses) {
        if ($passDefinition -isnot [System.Collections.IDictionary]) {
            throw 'Each item in Definition.Settings must be a hashtable or ordered hashtable.'
        }

        $passName = Get-OORequiredString -Map $passDefinition -Key 'Pass'
        $passKey = $passName.ToLowerInvariant()
        if (!$script:CanonicalPasses.Contains($passKey)) {
            throw ('Unsupported Windows Setup configuration pass: {0}' -f $passName)
        }
        $passName = $script:CanonicalPasses[$passKey]

        if (!$passDefinition.Contains('Components')) {
            throw ('The "{0}" pass must contain a Components collection.' -f $passName)
        }

        $components = @($passDefinition['Components'])
        if ($components.Count -eq 0) {
            throw ('The "{0}" pass must contain at least one component.' -f $passName)
        }

        $settingsNode = $document.CreateElement('settings', $script:UnattendNamespace)
        $settingsNode.SetAttribute('pass', $passName)
        [void]$root.AppendChild($settingsNode)

        foreach ($componentDefinition in $components) {
            if ($componentDefinition -isnot [System.Collections.IDictionary]) {
                throw ('Every component in the "{0}" pass must be a hashtable or ordered hashtable.' -f $passName)
            }

            $componentName = Get-OORequiredString -Map $componentDefinition -Key 'Name'
            $architecture = (Get-OORequiredString -Map $componentDefinition -Key 'ProcessorArchitecture').ToLowerInvariant()
            $publicKeyToken = (Get-OORequiredString -Map $componentDefinition -Key 'PublicKeyToken').ToLowerInvariant()
            $language = Get-OORequiredString -Map $componentDefinition -Key 'Language'
            $versionScope = Get-OORequiredString -Map $componentDefinition -Key 'VersionScope'

            if ($script:AllowedArchitectures -notcontains $architecture) {
                throw ('Unsupported processor architecture "{0}".' -f $architecture)
            }

            if ($publicKeyToken -notmatch '^[0-9a-f]{16}$') {
                throw ('The component "{0}" must use a 16-character hexadecimal PublicKeyToken.' -f $componentName)
            }

            if ($versionScope -ieq 'sxs') {
                $versionScope = 'SxS'
            }
            elseif ($versionScope -ieq 'nonsxs') {
                $versionScope = 'nonSxS'
            }
            else {
                throw ('Unsupported VersionScope "{0}". Use SxS or nonSxS.' -f $versionScope)
            }

            if (!$componentDefinition.Contains('Values') -or $componentDefinition['Values'] -isnot [System.Collections.IDictionary]) {
                throw ('The component "{0}" must contain a Values hashtable.' -f $componentName)
            }

            $values = $componentDefinition['Values']
            if ($values.Count -eq 0) {
                throw ('The component "{0}" must contain at least one setting in Values.' -f $componentName)
            }

            $componentNode = $document.CreateElement('component', $script:UnattendNamespace)
            $componentNode.SetAttribute('name', $componentName)
            $componentNode.SetAttribute('processorArchitecture', $architecture)
            $componentNode.SetAttribute('publicKeyToken', $publicKeyToken)
            $componentNode.SetAttribute('language', $language)
            $componentNode.SetAttribute('versionScope', $versionScope)
            [void]$settingsNode.AppendChild($componentNode)

            foreach ($key in $values.Keys) {
                Add-OOAnswerFileValue -Document $document -Parent $componentNode -ElementName ([string]$key) -Value $values[$key]
            }
        }
    }

    $tempName = '.{0}.{1}.tmp' -f [System.IO.Path]::GetFileName($fullPath), ([guid]::NewGuid().ToString('N'))
    $tempPath = Join-Path -Path $parentPath -ChildPath $tempName
    $writer = $null

    try {
        $writerSettings = New-Object System.Xml.XmlWriterSettings
        $writerSettings.Encoding = New-Object System.Text.UTF8Encoding($false)
        $writerSettings.Indent = $true
        $writerSettings.IndentChars = '  '
        $writerSettings.NewLineHandling = [System.Xml.NewLineHandling]::Replace
        $writerSettings.CloseOutput = $true

        $writer = [System.Xml.XmlWriter]::Create($tempPath, $writerSettings)
        $document.Save($writer)
        $writer.Dispose()
        $writer = $null

        if (Test-Path -LiteralPath $fullPath) {
            Move-Item -LiteralPath $tempPath -Destination $fullPath -Force -ErrorAction Stop
        }
        else {
            [System.IO.File]::Move($tempPath, $fullPath)
        }
    }
    finally {
        if ($null -ne $writer) {
            $writer.Dispose()
        }
        if (Test-Path -LiteralPath $tempPath) {
            Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        }
    }

    return (Get-Item -LiteralPath $fullPath)
}

Export-ModuleMember -Function New-OptimizeOfflineAnswerFile
