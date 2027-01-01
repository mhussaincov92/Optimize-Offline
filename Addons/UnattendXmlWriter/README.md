# Unattend XML Writer add-on

This is the first deliverable from the XML-writer item in the original Optimize-Offline roadmap. It adds a separate PowerShell 5.1-compatible add-on; it does not change the existing optimizer or its Additional.Unattend behaviour.

## What it does

- Creates an answer-file document using Microsoft's urn:schemas-microsoft-com:unattend namespace.
- Writes configuration passes and component identity attributes.
- Builds nested XML elements from ordered hashtables, including repeated elements from arrays.
- Escapes text safely through the .NET XML DOM.
- Writes UTF-8 XML without a byte-order mark.
- Refuses to overwrite an existing file unless -Force is supplied.
- Accepts a structured hashtable or an object produced by ConvertFrom-Json.

It deliberately does not claim that arbitrary setting names or values are valid for every Windows release. The Windows unattended-setup schema is version- and component-specific. Always validate the output in Windows System Image Manager (Windows SIM) against the exact image/catalog before using it to install or deploy Windows.

## Example

~~~powershell
Import-Module .\Addons\UnattendXmlWriter\UnattendXmlWriter.psm1 -Force

$definition = [ordered]@{
    Settings = @(
        [ordered]@{
            Pass = 'oobeSystem'
            Components = @(
                [ordered]@{
                    Name = 'Microsoft-Windows-International-Core'
                    ProcessorArchitecture = 'amd64'
                    PublicKeyToken = '31bf3856ad364e35'
                    Language = 'neutral'
                    VersionScope = 'nonSxS'
                    Values = [ordered]@{
                        InputLocale = 'en-GB'
                        SystemLocale = 'en-GB'
                        UILanguage = 'en-GB'
                        UserLocale = 'en-GB'
                    }
                }
            )
        }
    )
}

New-OptimizeOfflineAnswerFile -Definition $definition -Path .\unattend.xml
~~~

The generated file can then be placed in Content\Additional\Unattend and enabled using the existing Additional.Unattend option in Configuration.json.

## Definition format

The top-level object has a Settings collection. Each entry has:

- Pass: one of windowsPE, offlineServicing, generalize, specialize, auditSystem, auditUser, or oobeSystem.
- Components: one or more component definitions.

Each component definition has:

- Name
- ProcessorArchitecture: amd64, x86, arm, arm64, neutral, or wow64
- PublicKeyToken: 16 hexadecimal characters
- Language: normally neutral or a language tag
- VersionScope: nonSxS or SxS
- Values: an ordered hashtable of setting names and values

A nested hashtable creates nested XML elements. An array creates repeated elements with the same name. Strings, numbers, booleans, and dates are supported. A Boolean is written as lowercase true or false; null values are rejected rather than silently omitted.

Use ordered hashtables when the order of elements matters to the answer-file component schema.

## Validation and safety

The add-on validates the XML element names, required component attributes, configuration-pass names, architecture labels, and public-key-token format. It does not validate component names or setting names against a Windows image catalog, and it does not prove that a setting is supported by a particular Windows build. Windows SIM validation and installation testing in a disposable virtual machine remain required.

The writer generates a file only. It does not mount an image, apply an answer file, change a live Windows installation, partition a disk, or deploy an image.
