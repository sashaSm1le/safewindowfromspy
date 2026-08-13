$GEMINI_API_KEY=""

$script:PreviousIntID=$null

$script:History=@()

$screenshots=[System.Collections.Generic.List[string]]::new()

function Get-ScreenAsBase64 {
    $screen = [System.Windows.Forms.Screen]::PrimaryScreen
    $bounds = $screen.Bounds

    $bitmap = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    
    $graphics.CopyFromScreen($bounds.X, $bounds.Y, 0, 0, $bounds.Size)

    $memoryStream = New-Object System.IO.MemoryStream
    $bitmap.Save($memoryStream, [System.Drawing.Imaging.ImageFormat]::Jpeg)

    $base64String = [Convert]::ToBase64String($memoryStream.ToArray())

    $graphics.Dispose()
    $bitmap.Dispose()
    $memoryStream.Dispose()

    return $base64String
}

function Send-GeminiVisionRequest {
    param (
        [string]$ApiKey,
        [string]$model="gemini-flash-latest",
        [string[]]$Base64Images,
        [string]$Prompt,
        [array]$History=@(),
        [string]$SysInstruction
    )
    if (-not $HistoryCheckBox.Checked) {$History=@()}

    $uri = "https://generativelanguage.googleapis.com/v1beta/interactions"
    
    $headers = @{
        "x-goog-api-key" = $ApiKey
        "Content-Type" = "application/json; charset=utf-8"
    }

    $usercontent=@(
        [ordered]@{
            type="text"
            text=$Prompt
        }
    )


    foreach ($base64 in $Base64Images) {
        if (-not [string]::IsNullOrEmpty($base64)) {
            $usercontent += @{
                type = "image"
                data = $base64
                mime_type = "image/jpeg"
            }
        }
    }


    $user_input =[ordered]@{  
            type = "user_input"
            content = $usercontent 
        }

    $History+=$user_input

    $bodyObject = [ordered]@{
        model = $model
        input = $History
    }

    if ($SysInstruction) {
        $bodyObject+=@{system_instruction = $SysInstruction}
    }

    $utf8Body = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $bodyObject -Depth 10 -Compress))

    try {
        $response = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body $utf8Body
        $text=[System.Text.Encoding]::UTF8.GetString([System.Text.Encoding]::GetEncoding(28591).GetBytes($response.steps.content.text))
        $modelcontent=@(
            [ordered]@{
                type="text"
                text=$text
            }
        )
        $model_output=[ordered]@{
            type = "model_output"     
            content = $modelcontent
        }
        return @{Success=1; Text=$text; ID=$response.id; Steps=@($user_input;$model_output)}
    }
    catch {
        $responseStream = $_.Exception.Response.GetResponseStream()
        $Text=$_.Exception.Message
        $StatusCode=$_.Exception.Response.StatusCode
        if ($responseStream) {
            $reader = New-Object System.IO.StreamReader($responseStream)
            $errorJson = $reader.ReadToEnd()
            $errorMsg = (ConvertFrom-Json $errorJson).error.message
            if ($errorMsg) {
                $Text="Google API Error ($StatusCode): $errorMsg"
            } else {
                $Text="Error : $errorJson"
            }
        }
        return @{Success=0; Text=$Text}
    }
}

function Add-GeminiFormattedText {
    param (
        [System.Windows.Forms.RichTextBox]$RichTextBox,
        [string]$MarkdownText
    )

    if ([string]::IsNullOrEmpty($MarkdownText)) { return }

    # Отключаем перерисовку для быстрой работы без мерцания
    $RichTextBox.SuspendLayout()

    # Базовые размеры и шрифты
    $baseFontSize = 10.5
    $fontFamily   = "Segoe UI Emoji"
    $codeFamily   = "Consolas"

    $fontNormal = New-Object System.Drawing.Font($fontFamily, $baseFontSize, [System.Drawing.FontStyle]::Regular)
    $fontBold   = New-Object System.Drawing.Font($fontFamily, $baseFontSize, [System.Drawing.FontStyle]::Bold)
    $fontItalic = New-Object System.Drawing.Font($fontFamily, $baseFontSize, [System.Drawing.FontStyle]::Italic)
    $fontCode   = New-Object System.Drawing.Font($codeFamily, 10, [System.Drawing.FontStyle]::Regular)

    # Каждая переменная строго на своей строке
    $colorDefault    = $RichTextBox.ForeColor
    $colorHeader     = [System.Drawing.Color]::DarkBlue
    $colorInlineCode = [System.Drawing.Color]::DarkRed
    $bgInlineCode    = [System.Drawing.Color]::FromArgb(240, 240, 240)
    $colorBlockCode  = [System.Drawing.Color]::DarkGreen

    # Перевод строки без использования экранированных кавычек
    $NL = [Environment]::NewLine

    # Разбиваем текст ответа на строки
    $lines = $MarkdownText -split '\r?\n'
    $inCodeBlock = $false

    foreach ($line in $lines) {
        # 1. Блоки кода (```)
        if ($line -match '^```') {
            $inCodeBlock = -not $inCodeBlock
            continue
        }

        if ($inCodeBlock) {
            $RichTextBox.SelectionStart     = $RichTextBox.TextLength
            $RichTextBox.SelectionFont      = $fontCode
            $RichTextBox.SelectionColor     = $colorBlockCode
            $RichTextBox.SelectionBackColor = $bgInlineCode
            
            $RichTextBox.AppendText("    " + $line + $NL)
            
            $RichTextBox.SelectionBackColor = $RichTextBox.BackColor
            continue
        }

        # 2. Заголовки (# Header)
        if ($line -match '^(#+)\s+(.*)') {
            $level      = $Matches[1].Length
            $headerText = $Matches[2]
            
            $headerSize = [math]::Max(11, 16 - $level)
            $fontHeader = New-Object System.Drawing.Font($fontFamily, $headerSize, [System.Drawing.FontStyle]::Bold)

            $RichTextBox.SelectionStart = $RichTextBox.TextLength
            $RichTextBox.SelectionFont  = $fontHeader
            $RichTextBox.SelectionColor = $colorHeader
            $RichTextBox.AppendText($headerText + $NL + $NL)
            continue
        }

        # 3. Списки
        $currentLine = $line
        if ($currentLine -match '^\s*[\*\-]\s+(.*)') {
            $RichTextBox.SelectionStart = $RichTextBox.TextLength
            $RichTextBox.SelectionFont  = $fontBold
            $RichTextBox.SelectionColor = $colorDefault
            $RichTextBox.AppendText(" • ")
            $currentLine = $Matches[1]
        }

        # 4. Встроенные стили (**жирный**, *курсив*, `код`)
        $tokens = [regex]::Split($currentLine, '(\*\*.*?\*\*|\*.*?\*|`.*?`)')

        foreach ($token in $tokens) {
            if ([string]::IsNullOrEmpty($token)) { continue }

            $RichTextBox.SelectionStart = $RichTextBox.TextLength

            # **жирный**
            if ($token -match '^\*\*(.*?)\*\*$') {
                $RichTextBox.SelectionFont  = $fontBold
                $RichTextBox.SelectionColor = $colorDefault
                $RichTextBox.AppendText($Matches[1])
            }
            # *курсив*
            elseif ($token -match '^\*(.*?)\*$') {
                $RichTextBox.SelectionFont  = $fontItalic
                $RichTextBox.SelectionColor = $colorDefault
                $RichTextBox.AppendText($Matches[1])
            }
            # `код`
            elseif ($token -match '^`(.*?)`$') {
                $RichTextBox.SelectionFont      = $fontCode
                $RichTextBox.SelectionColor     = $colorInlineCode
                $RichTextBox.SelectionBackColor = $bgInlineCode
                $RichTextBox.AppendText($Matches[1])
                $RichTextBox.SelectionBackColor = $RichTextBox.BackColor
            }
            # Обычный текст
            else {
                $RichTextBox.SelectionFont  = $fontNormal
                $RichTextBox.SelectionColor = $colorDefault
                $RichTextBox.AppendText($token)
            }
        }

        # Конец строки
        $RichTextBox.SelectionStart = $RichTextBox.TextLength
        $RichTextBox.AppendText($NL)
    }

    # Прокручиваем в конец и возобновляем отрисовку
    $RichTextBox.SelectionStart = $RichTextBox.TextLength
    $RichTextBox.ScrollToCaret()
    $RichTextBox.ResumeLayout()
}

$signature = @"
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint dwAffinity);
"@


$User32 = Add-Type -MemberDefinition $signature -Name "Win32DisplayAffinity" -Namespace "Win32" -PassThru


Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing


$form = New-Object System.Windows.Forms.Form
$form.Text = "Safe window from spy"
$form.Size = New-Object System.Drawing.Size(480, 375)
$form.BackColor = [System.Drawing.Color]::FromArgb(32, 32, 32) # Тёмный фон
$form.ForeColor = [System.Drawing.Color]::White
$form.StartPosition = "CenterScreen"


$form.ShowInTaskbar = $false
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedToolWindow
$form.TopMost = $true  

$mainPanel = New-Object System.Windows.Forms.Panel
$mainPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
$form.Controls.Add($mainPanel)

$headerLabel = New-Object System.Windows.Forms.Label
$headerLabel.Text = "Status: "
$headerLabel.AutoSize = $true
$headerLabel.Location = New-Object System.Drawing.Point(20, 15)
$headerLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$mainPanel.Controls.Add($headerLabel)


$settingsButton = New-Object System.Windows.Forms.Button
$settingsButton.Text = [char]::ConvertFromUtf32(0x26EF)
$settingsButton.Location = New-Object System.Drawing.Point(400, 5)
$settingsButton.Size = New-Object System.Drawing.Size(28, 28)
$settingsButton.Font = New-Object System.Drawing.Font("Segoe UI Symbol", 16)
$settingsButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$settingsButton.FlatAppearance.BorderSize = 0
$settingsButton.BackColor = [System.Drawing.Color]::RoyalBlue
$settingsButton.ForeColor = [System.Drawing.Color]::White
$mainPanel.Controls.Add($settingsButton)


$settingsPanel = New-Object System.Windows.Forms.Panel
$settingsPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
$settingsPanel.Visible = $false 
$form.Controls.Add($settingsPanel)


$inputTextBox = New-Object System.Windows.Forms.TextBox
$inputTextBox.Location = New-Object System.Drawing.Point(20, 295)
$inputTextBox.Size = New-Object System.Drawing.Size(260, 25)
$inputTextBox.Font = New-Object System.Drawing.Font("Arial", 10)
$inputTextBox.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 48)
$inputTextBox.ForeColor = [System.Drawing.Color]::White
$inputTextBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$mainPanel.Controls.Add($inputTextBox)


$submitButton = New-Object System.Windows.Forms.Button
$submitButton.Text = [char]::ConvertFromUtf32(0x27A4)
$submitButton.Location = New-Object System.Drawing.Point(285, 295)
$submitButton.Size = New-Object System.Drawing.Size(30, 25)
$submitButton.Font = New-Object System.Drawing.Font("Segoe UI Symbol", 16)
$submitButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$submitButton.FlatAppearance.BorderSize = 0
$submitButton.BackColor = [System.Drawing.Color]::RoyalBlue
$submitButton.ForeColor = [System.Drawing.Color]::White
$mainPanel.Controls.Add($submitButton)

$ScreenButton = New-Object System.Windows.Forms.Button
$ScreenButton.Text = [char]::ConvertFromUtf32(0x1F4F7)
$ScreenButton.Location = New-Object System.Drawing.Point(320, 295)
$ScreenButton.Size = New-Object System.Drawing.Size(65, 25)
$ScreenButton.Font = New-Object System.Drawing.Font("Segoe UI Symbol", 13)
$ScreenButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$ScreenButton.FlatAppearance.BorderSize = 0
$ScreenButton.BackColor = [System.Drawing.Color]::RoyalBlue
$ScreenButton.ForeColor = [System.Drawing.Color]::White
$mainPanel.Controls.Add($ScreenButton)



$DelButton = New-Object System.Windows.Forms.Button
$DelButton.Text = [char]::ConvertFromUtf32(0x1F4F7)+[char]::ConvertFromUtf32(0x274C)
$DelButton.Size = New-Object System.Drawing.Size(65, 25)
$DelButton.Location = New-Object System.Drawing.Point(390, 295)
$DelButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$DelButton.Font = New-Object System.Drawing.Font("Segoe UI Symbol", 13)
$DelButton.FlatAppearance.BorderSize = 0
$DelButton.BackColor = [System.Drawing.Color]::RoyalBlue
$DelButton.ForeColor = [System.Drawing.Color]::White
$mainPanel.Controls.Add($DelButton)


$outputTextBox = New-Object System.Windows.Forms.RichTextBox
$outputTextBox.Location = New-Object System.Drawing.Point(20, 35)
$outputTextBox.Size = New-Object System.Drawing.Size(415, 250) 
$outputTextBox.Font = New-Object System.Drawing.Font("Segoe UI Emoji", 11, [System.Drawing.FontStyle]::Regular)
$outputTextBox.Multiline = $true                             
$outputTextBox.ReadOnly = $true                               
$outputTextBox.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical 
$outputTextBox.BackColor = [System.Drawing.Color]::White     
$outputTextBox.Text = ""
$outputTextBox.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 48)
$outputTextBox.ForeColor = [System.Drawing.Color]::White
$outputTextBox.BorderStyle = [System.Windows.Forms.BorderStyle]::None
$mainPanel.Controls.Add($outputTextBox)


$ApiLabel = New-Object System.Windows.Forms.Label
$ApiLabel.Text = "API Key : "
$ApiLabel.AutoSize = $true
$ApiLabel.Location = New-Object System.Drawing.Point(20, 5)
$ApiLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$settingsPanel.Controls.Add($ApiLabel)


$apiBox = New-Object System.Windows.Forms.TextBox
$apiBox.Location = New-Object System.Drawing.Point(20, 25)
$apiBox.Size = New-Object System.Drawing.Size(260, 25)
$apiBox.Font = New-Object System.Drawing.Font("Arial", 10)
$apiBox.Text = $GEMINI_API_KEY
$apiBox.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 48)
$apiBox.ForeColor = [System.Drawing.Color]::White
$apiBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$settingsPanel.Controls.Add($APIBox)


$ModelLabel = New-Object System.Windows.Forms.Label
$ModelLabel.Text = "Model : "
$ModelLabel.AutoSize = $true
$ModelLabel.Location = New-Object System.Drawing.Point(20, 55)
$ModelLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$settingsPanel.Controls.Add($ModelLabel)


$ModelBox = New-Object System.Windows.Forms.TextBox
$ModelBox.Location = New-Object System.Drawing.Point(20, 75)
$ModelBox.Size = New-Object System.Drawing.Size(150, 25)
$ModelBox.Font = New-Object System.Drawing.Font("Arial", 10)
$ModelBox.Text = "gemini-flash-latest"
$ModelBox.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 48)
$ModelBox.ForeColor = [System.Drawing.Color]::White
$ModelBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$settingsPanel.Controls.Add($ModelBox)


$opacityLabel = New-Object System.Windows.Forms.Label
$opacityLabel.Text = "Opacity: 100%"
$opacityLabel.AutoSize = $true
$opacityLabel.Location = New-Object System.Drawing.Point(30, 125)
$opacityLabel.Font = New-Object System.Drawing.Font("Arial", 10)
$settingsPanel.Controls.Add($opacityLabel)

$opacityTrackBar = New-Object System.Windows.Forms.TrackBar
$opacityTrackBar.Minimum = 30   
$opacityTrackBar.Maximum = 100 
$opacityTrackBar.Value = 100 
$opacityTrackBar.TickFrequency = 10
$opacityTrackBar.Location = New-Object System.Drawing.Point(25, 150)
$opacityTrackBar.Size = New-Object System.Drawing.Size(300, 45)
$settingsPanel.Controls.Add($opacityTrackBar)

$HistoryCheckBox = New-Object System.Windows.Forms.CheckBox
$HistoryCheckBox.Text = "Use history (more tokens usage)"
$HistoryCheckBox.Checked = $true
$HistoryCheckBox.AutoSize = $true
$HistoryCheckBox.Location = New-Object System.Drawing.Point(25, 195)
$HistoryCheckBox.Font = New-Object System.Drawing.Font("Arial", 10)
$settingsPanel.Controls.Add($HistoryCheckBox)

$SysInstructionLabel = New-Object System.Windows.Forms.Label
$SysInstructionLabel.Text = "System Instruction : "
$SysInstructionLabel.AutoSize = $true
$SysInstructionLabel.Location = New-Object System.Drawing.Point(25, 225)
$SysInstructionLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$settingsPanel.Controls.Add($SysInstructionLabel)

$SysInstructionTextBox= New-Object System.Windows.Forms.TextBox
$SysInstructionTextBox.Location = New-Object System.Drawing.Point(20, 250)
$SysInstructionTextBox.Size = New-Object System.Drawing.Size(400, 70)
$SysInstructionTextBox.Font = New-Object System.Drawing.Font("Arial", 10)
$SysInstructionTextBox.Multiline = $true
$SysInstructionTextBox.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical 
$SysInstructionTextBox.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 48)
$SysInstructionTextBox.ForeColor = [System.Drawing.Color]::White
$SysInstructionTextBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$settingsPanel.Controls.Add($SysInstructionTextBox)

$backButton = New-Object System.Windows.Forms.Button
$backButton.Text = "Back"
$backButton.Size = New-Object System.Drawing.Size(90, 35)
$backButton.Location = New-Object System.Drawing.Point(350, 5)
$backButton.Font = New-Object System.Drawing.Font("Arial", 10)
$settingsPanel.Controls.Add($backButton)

$settingsButton.Add_Click({
    $mainPanel.Visible = $false
    $settingsPanel.Visible = $true
})


$backButton.Add_Click({
    $settingsPanel.Visible = $false
    $mainPanel.Visible = $true
})


$ScreenButton.Add_Click({
    $screenshots.Add($(Get-ScreenAsBase64))
    if ($screenshots.Count -gt 99) {
        $ScreenButton.Text=[char]::ConvertFromUtf32(0x1F4F7) + "99+"
    } else {
        $ScreenButton.Text=[char]::ConvertFromUtf32(0x1F4F7) + "$($screenshots.Count)"
    }
})


$DelButton.Add_Click({
    if ($screenshots.Count) {
        $screenshots.RemoveAt($screenshots.Count - 1)
        if ($screenshots.Count) {
            $ScreenButton.Text=[char]::ConvertFromUtf32(0x1F4F7) + "$($screenshots.Count)"
        } else {
            $ScreenButton.Text=[char]::ConvertFromUtf32(0x1F4F7) 
        }
    }
})


$SendMsg = {
    if (-not $apiBox.Text) {
        $outputTextBox.SelectionColor = [System.Drawing.Color]::Red
        $outputTextBox.AppendText("[$((Get-Date).ToLongTimeString())] Enter APi key in settings... `r`n`r`n")
    }
    elseif (-not $inputTextBox.Text -and -not $screenshots.Count) {
        $outputTextBox.SelectionColor = [System.Drawing.Color]::Red
        $outputTextBox.AppendText("[$((Get-Date).ToLongTimeString())] There is no prompt... `r`n`r`n")
    }
    else {
        $headerLabel.Text="Status: Sending request..."
        $outputTextBox.AppendText("[$((Get-Date).ToLongTimeString())] $($inputTextBox.Text) `r`n`r`n")
        $answer=Send-GeminiVisionRequest -ApiKey $apiBox.Text -model $ModelBox.Text -Base64Images $screenshots -Prompt $inputTextBox.Text -History $History -SysInstruction $SysInstructionTextBox.Text
        if ($answer.Success) {
            $script:PreviousIntID = $answer.ID
            $script:History+=$answer.Steps
            Add-GeminiFormattedText -RichTextBox $outputTextBox -MarkdownText "[$((Get-Date).ToLongTimeString())] $($answer.Text) `r`n`r`n"
        } 
        else {
            $outputTextBox.SelectionColor = [System.Drawing.Color]::Red
            $outputTextBox.AppendText("[$((Get-Date).ToLongTimeString())] $($answer.Text) `r`n`r`n")
        }
        Write-Host $answer.Raw
        $headerLabel.Text="Status: Screenshot $($screenshots.Count)"
    }
}

$submitButton.Add_Click($SendMsg)

$inputTextBox.Add_KeyDown({
    if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        & $SendMsg
        $_.SuppressKeyPress = $true
    }
})

$opacityTrackBar.Add_Scroll({
    $val = $opacityTrackBar.Value
    $form.Opacity = $val / 100
    $opacityLabel.Text = "Opacity: $val%"
})


$hwnd = $form.Handle

$WDA_EXCLUDEFROMCAPTURE = 0x00000011

$result = [Win32.Win32DisplayAffinity]::SetWindowDisplayAffinity($hwnd, $WDA_EXCLUDEFROMCAPTURE)

if ($result) {
    Write-Host "Success." -ForegroundColor Green
} else {
    $lastError = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    Write-Host "Error Win32: $lastError" -ForegroundColor Red
}

[System.Windows.Forms.Application]::Run($form)
