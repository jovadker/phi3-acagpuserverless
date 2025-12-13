# Stop execution on any error
$ErrorActionPreference = "Stop"

#az login --tenant d48594cd-9d21-483f-a3f0-b10090b34d90

# Deploy infrastructure using Bicep
Write-Host "Deploying infrastructure..." -ForegroundColor Cyan
az deployment group create `
    --resource-group GPU.LLM.RG `
    --template-file .\infra\main.bicep `
    --parameters .\infra\main.parameters.json
if ($LASTEXITCODE -ne 0) { throw "Infrastructure deployment failed" }

Write-Host "Logging into ACR..." -ForegroundColor Cyan
az acr login --name jvllmcontainers
if ($LASTEXITCODE -ne 0) { throw "ACR login failed" }

Write-Host "Building Docker image..." -ForegroundColor Cyan
$buildTime = Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ"
az acr build --registry jvllmcontainers --resource-group GPU.LLM.RG --image phi-3-gpu:latest --build-arg "BUILD_TIME=$buildTime" .
if ($LASTEXITCODE -ne 0) { throw "Docker build failed" }

# Delete existing container app if it exists
Write-Host "Deleting existing container app..." -ForegroundColor Cyan
az containerapp delete --name phi-3-gpu --resource-group GPU.LLM.RG --yes

Write-Host "Creating container app..." -ForegroundColor Cyan
#create a container app with system-assigned identity
az containerapp create --name phi-3-gpu `
    --resource-group GPU.LLM.RG `
    --image jvllmcontainers.azurecr.io/phi-3-gpu:latest `
    --cpu 4 --memory 8Gi --environment me-gpullm `
    --registry-server jvllmcontainers.azurecr.io `
    --ingress 'external' --target-port 5000 --workload-profile-name NC24-A100 `
    --env-vars CUDA_VISIBLE_DEVICES=0 NVIDIA_VISIBLE_DEVICES=all NVIDIA_DRIVER_CAPABILITIES=compute,utility `
    --min-replicas 1 --max-replicas 2 --system-assigned
if ($LASTEXITCODE -ne 0) { throw "Container app creation failed" }

# Assign AcrPull role to the container app's managed identity
Write-Host "Assigning AcrPull role..." -ForegroundColor Cyan
$principalId = az containerapp show --name phi-3-gpu --resource-group GPU.LLM.RG --query identity.principalId -o tsv
if ($LASTEXITCODE -ne 0) { throw "Failed to get principal ID" }

$acrId = az acr show --name jvllmcontainers --resource-group GPU.LLM.RG --query id -o tsv
if ($LASTEXITCODE -ne 0) { throw "Failed to get ACR ID" }

az role assignment create --assignee $principalId --role AcrPull --scope $acrId
if ($LASTEXITCODE -ne 0) { throw "Failed to assign AcrPull role" }

Write-Host "Deployment completed successfully!" -ForegroundColor Green
