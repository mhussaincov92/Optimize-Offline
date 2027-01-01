BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\Addons\UnattendXmlWriter\UnattendXmlWriter.psm1'
    Import-Module $modulePath -Force

    $script:TestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('OptimizeOffline-AnswerFileTests-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:TestRoot -Force | Out-Null

    $script:Definition = [ordered]@{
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
}

AfterAll {
    Remove-Module UnattendXmlWriter -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $script:TestRoot) {
        Remove-Item -LiteralPath $script:TestRoot -Recurse -Force
    }
}

Describe 'New-OptimizeOfflineAnswerFile' {
    It 'writes the standard unattend namespace and component attributes' {
        $path = Join-Path $script:TestRoot 'basic.xml'
        New-OptimizeOfflineAnswerFile -Definition $script:Definition -Path $path | Out-Null

        $xml = [xml](Get-Content -LiteralPath $path -Raw)
        $ns = New-Object System.Xml.XmlNamespaceManager -ArgumentList $xml.NameTable
        $ns.AddNamespace('u', 'urn:schemas-microsoft-com:unattend')

        $root = $xml.SelectSingleNode('/u:unattend', $ns)
        $settings = $xml.SelectSingleNode('/u:unattend/u:settings', $ns)
        $component = $xml.SelectSingleNode('/u:unattend/u:settings/u:component', $ns)

        $root | Should -Not -BeNullOrEmpty
        $settings.GetAttribute('pass') | Should -Be 'oobeSystem'
        $component.GetAttribute('name') | Should -Be 'Microsoft-Windows-International-Core'
        $component.GetAttribute('processorArchitecture') | Should -Be 'amd64'
        $component.GetAttribute('publicKeyToken') | Should -Be '31bf3856ad364e35'
        $component.GetAttribute('language') | Should -Be 'neutral'
        $component.GetAttribute('versionScope') | Should -Be 'nonSxS'
    }

    It 'writes nested values, repeated array elements, booleans, and escaped text' {
        $path = Join-Path $script:TestRoot 'nested.xml'
        $definition = [ordered]@{
            Settings = @(
                [ordered]@{
                    Pass = 'specialize'
                    Components = @(
                        [ordered]@{
                            Name = 'Example-Component'
                            ProcessorArchitecture = 'amd64'
                            PublicKeyToken = '31bf3856ad364e35'
                            Language = 'neutral'
                            VersionScope = 'nonSxS'
                            Values = [ordered]@{
                                Enabled = $true
                                DisplayName = 'A & B < C'
                                Group = [ordered]@{ Item = @('first', 'second') }
                            }
                        }
                    )
                }
            )
        }

        New-OptimizeOfflineAnswerFile -Definition $definition -Path $path | Out-Null
        $xml = [xml](Get-Content -LiteralPath $path -Raw)
        $ns = New-Object System.Xml.XmlNamespaceManager -ArgumentList $xml.NameTable
        $ns.AddNamespace('u', 'urn:schemas-microsoft-com:unattend')

        $xml.SelectSingleNode('//u:Enabled', $ns).InnerText | Should -Be 'true'
        $xml.SelectSingleNode('//u:DisplayName', $ns).InnerText | Should -Be 'A & B < C'
        $xml.SelectNodes('//u:Group/u:Item', $ns).Count | Should -Be 2
        $xml.SelectSingleNode('//u:Group/u:Item[2]', $ns).InnerText | Should -Be 'second'
    }

    It 'accepts objects produced by ConvertFrom-Json' {
        $path = Join-Path $script:TestRoot 'json-input.xml'
        $json = @'
{
  "Settings": [
    {
      "Pass": "specialize",
      "Components": [
        {
          "Name": "Example-Component",
          "ProcessorArchitecture": "amd64",
          "PublicKeyToken": "31bf3856ad364e35",
          "Language": "neutral",
          "VersionScope": "nonSxS",
          "Values": {
            "ComputerName": "TEST-PC"
          }
        }
      ]
    }
  ]
}
'@
        $definition = $json | ConvertFrom-Json
        New-OptimizeOfflineAnswerFile -Definition $definition -Path $path | Out-Null

        $xml = [xml](Get-Content -LiteralPath $path -Raw)
        $xml.DocumentElement.LocalName | Should -Be 'unattend'
    }

    It 'rejects unsupported configuration passes' {
        $path = Join-Path $script:TestRoot 'invalid-pass.xml'
        $definition = [ordered]@{
            Settings = @(
                [ordered]@{
                    Pass = 'notAWindowsPass'
                    Components = @([ordered]@{
                        Name = 'Example'
                        ProcessorArchitecture = 'amd64'
                        PublicKeyToken = '31bf3856ad364e35'
                        Language = 'neutral'
                        VersionScope = 'nonSxS'
                        Values = [ordered]@{ ExampleSetting = 'value' }
                    })
                }
            )
        }

        { New-OptimizeOfflineAnswerFile -Definition $definition -Path $path } | Should -Throw '*Unsupported Windows Setup configuration pass*'
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'rejects invalid XML element names' {
        $path = Join-Path $script:TestRoot 'invalid-element.xml'
        $definition = [ordered]@{
            Settings = @(
                [ordered]@{
                    Pass = 'specialize'
                    Components = @([ordered]@{
                        Name = 'Example'
                        ProcessorArchitecture = 'amd64'
                        PublicKeyToken = '31bf3856ad364e35'
                        Language = 'neutral'
                        VersionScope = 'nonSxS'
                        Values = [ordered]@{ 'not a valid element' = 'value' }
                    })
                }
            )
        }

        { New-OptimizeOfflineAnswerFile -Definition $definition -Path $path } | Should -Throw '*not a valid XML element name*'
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'rejects null settings rather than writing an ambiguous empty value' {
        $path = Join-Path $script:TestRoot 'null-value.xml'
        $definition = [ordered]@{
            Settings = @(
                [ordered]@{
                    Pass = 'specialize'
                    Components = @([ordered]@{
                        Name = 'Example'
                        ProcessorArchitecture = 'amd64'
                        PublicKeyToken = '31bf3856ad364e35'
                        Language = 'neutral'
                        VersionScope = 'nonSxS'
                        Values = [ordered]@{ ExampleSetting = $null }
                    })
                }
            )
        }

        { New-OptimizeOfflineAnswerFile -Definition $definition -Path $path } | Should -Throw '*cannot be null*'
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'does not overwrite an existing file without Force' {
        $path = Join-Path $script:TestRoot 'existing.xml'
        Set-Content -LiteralPath $path -Value 'keep this file'

        { New-OptimizeOfflineAnswerFile -Definition $script:Definition -Path $path } | Should -Throw '*already exists*'
        (Get-Content -LiteralPath $path -Raw).Trim() | Should -Be 'keep this file'
    }

    It 'replaces an existing file when Force is supplied' {
        $path = Join-Path $script:TestRoot 'replace.xml'
        Set-Content -LiteralPath $path -Value 'old content'

        New-OptimizeOfflineAnswerFile -Definition $script:Definition -Path $path -Force | Out-Null
        [xml](Get-Content -LiteralPath $path -Raw) | Should -Not -BeNullOrEmpty
    }
}
