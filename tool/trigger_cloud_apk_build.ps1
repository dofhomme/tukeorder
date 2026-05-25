# Open GitHub Actions to manually run APK build (when git push fails).
$workflowUrl = 'https://github.com/dofhomme/tukeorder/actions/workflows/build-apk.yml'
Write-Host 'Opening GitHub Actions workflow page...' -ForegroundColor Cyan
Write-Host $workflowUrl
Write-Host ''
Write-Host 'Click: Run workflow -> branch main -> Run workflow' -ForegroundColor Yellow
Start-Process $workflowUrl
