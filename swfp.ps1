$GEMINI_API_KEY=""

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
        [string]$Prompt
    )

    $uri = "https://generativelanguage.googleapis.com/v1beta/models/$($model):generateContent?key=$ApiKey"
    
    $headers = @{
        "Content-Type" = "application/json; charset=utf-8"
    }

    $partsArray = @(
        @{ text = $Prompt }
    )

    foreach ($base64 in $Base64Images) {
        if (-not [string]::IsNullOrEmpty($base64)) {
            $partsArray += @{
                inlineData = @{
                    mimeType = "image/jpeg"
                    data     = $base64
                }
            }
        }
    }

    $bodyObject = @{
        contents = @(
            @{
                parts = $partsArray
            }
        )
    } | ConvertTo-Json -Depth 10 -Compress

    $utf8Body = [System.Text.Encoding]::UTF8.GetBytes($bodyObject)

    try {
        $response = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body $utf8Body
        return @(1, $Response.candidates.content.parts.text)
    }
    catch {
        $responseStream = $_.Exception.Response.GetResponseStream()
        if ($responseStream) {
            $reader = New-Object System.IO.StreamReader($responseStream)
            return @(0, "Google API Error: $($reader.ReadToEnd())")
        } else {
            return @(0, $_.Exception.Message)
        }
    }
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
$form.Size = New-Object System.Drawing.Size(480, 460)
$form.StartPosition = "CenterScreen"


$form.ShowInTaskbar = $false
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedToolWindow
$form.TopMost = $true  


$headerLabel = New-Object System.Windows.Forms.Label
$headerLabel.Text = "Status: "
$headerLabel.AutoSize = $true
$headerLabel.Location = New-Object System.Drawing.Point(20, 15)
$headerLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$form.Controls.Add($headerLabel)


$inputTextBox = New-Object System.Windows.Forms.TextBox
$inputTextBox.Location = New-Object System.Drawing.Point(20, 55)
$inputTextBox.Size = New-Object System.Drawing.Size(260, 25)
$inputTextBox.Font = New-Object System.Drawing.Font("Arial", 10)
$form.Controls.Add($inputTextBox)


$submitButton = New-Object System.Windows.Forms.Button
$submitButton.Text = "Send"
$submitButton.Location = New-Object System.Drawing.Point(295, 53)
$submitButton.Size = New-Object System.Drawing.Size(90, 28)
$submitButton.Font = New-Object System.Drawing.Font("Arial", 10)
$form.Controls.Add($submitButton)


$ScreenButton = New-Object System.Windows.Forms.Button
$ScreenButton.Text = "Screenshot"
$ScreenButton.Location = New-Object System.Drawing.Point(200, 13)
$ScreenButton.Size = New-Object System.Drawing.Size(90, 28)
$ScreenButton.Font = New-Object System.Drawing.Font("Arial", 10)
$form.Controls.Add($ScreenButton)



$DelButton = New-Object System.Windows.Forms.Button
$DelButton.Text = "Delete last screenshot"
$DelButton.Location = New-Object System.Drawing.Point(300, 13)
$DelButton.Size = New-Object System.Drawing.Size(150, 28)
$DelButton.Font = New-Object System.Drawing.Font("Arial", 10)
$form.Controls.Add($DelButton)


$outputTextBox = New-Object System.Windows.Forms.richTextBox
$outputTextBox.Location = New-Object System.Drawing.Point(20, 100)
$outputTextBox.Size = New-Object System.Drawing.Size(415, 200) 
$outputTextBox.Font = New-Object System.Drawing.Font("Arial", 11)
$outputTextBox.Multiline = $true                             
$outputTextBox.ReadOnly = $true                               
$outputTextBox.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical 
$outputTextBox.BackColor = [System.Drawing.Color]::White     
$outputTextBox.Text = ""
$form.Controls.Add($outputTextBox)


$ApiLabel = New-Object System.Windows.Forms.Label
$ApiLabel.Text = "API Key : "
$ApiLabel.AutoSize = $true
$ApiLabel.Location = New-Object System.Drawing.Point(20, 305)
$ApiLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$form.Controls.Add($ApiLabel)


$apiBox = New-Object System.Windows.Forms.TextBox
$apiBox.Location = New-Object System.Drawing.Point(20, 325)
$apiBox.Size = New-Object System.Drawing.Size(260, 25)
$apiBox.Font = New-Object System.Drawing.Font("Arial", 10)
$apiBox.Text = $GEMINI_API_KEY
$form.Controls.Add($APIBox)


$ModelLabel = New-Object System.Windows.Forms.Label
$ModelLabel.Text = "Model : "
$ModelLabel.AutoSize = $true
$ModelLabel.Location = New-Object System.Drawing.Point(20, 355)
$ModelLabel.Font = New-Object System.Drawing.Font("Arial", 10, [System.Drawing.FontStyle]::Italic)
$form.Controls.Add($ModelLabel)


$ModelBox = New-Object System.Windows.Forms.TextBox
$ModelBox.Location = New-Object System.Drawing.Point(20, 375)
$ModelBox.Size = New-Object System.Drawing.Size(150, 25)
$ModelBox.Font = New-Object System.Drawing.Font("Arial", 10)
$ModelBox.Text = "gemini-flash-latest"
$form.Controls.Add($ModelBox)


$ScreenButton.Add_Click({
    $screenshots.Add($(Get-ScreenAsBase64))
    $headerLabel.Text="Status: Screenshot $($screenshots.Count)"
})


$DelButton.Add_Click({
    if ($screenshots.Count) {
        $screenshots.RemoveAt($screenshots.Count - 1)
        $headerLabel.Text="Status: Screenshot $($screenshots.Count)"
    }
})


$submitButton.Add_Click({
    $headerLabel.Text="Status: Sending request..."
    $answer=Send-GeminiVisionRequest -ApiKey $apiBox.Text -model $ModelBox.Text -Base64Images $screenshots -Prompt $inputTextBox.Text
    if ($answer[0]) {$outputTextBox.SelectionColor = [System.Drawing.Color]::Green} else {$outputTextBox.SelectionColor = [System.Drawing.Color]::Red}
    $outputTextBox.AppendText("[$((Get-Date).ToLongTimeString())] $($answer[1]) `r`n`r`n")
    $headerLabel.Text="Status: Screenshot $($screenshots.Count)"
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
