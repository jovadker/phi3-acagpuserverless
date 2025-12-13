# Stage 1: Build stage with secret to download the model
FROM nvidia/cuda:12.4.0-devel-ubuntu22.04 AS builder

WORKDIR /app

# Set timezone non-interactively
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC

# Install Python 3.11
RUN apt-get update && apt-get install -y \
    software-properties-common \
    && add-apt-repository ppa:deadsnakes/ppa \
    && apt-get update && apt-get install -y \
    python3.11 \
    python3.11-venv \
    python3.11-dev \
    python3-pip \
    wget \
    && rm -rf /var/lib/apt/lists/*

# Create and activate a virtual environment
RUN python3.11 -m venv /app/venv
ENV PATH="/app/venv/bin:$PATH"

# Copy requirements for building llama-cpp-python
COPY requirements.txt .

# Install huggingface-hub and download model
RUN pip install --upgrade pip && \
    pip install -U "huggingface_hub" && \
    hf download microsoft/Phi-3-mini-4k-instruct-gguf Phi-3-mini-4k-instruct-q4.gguf --local-dir .

# Install llama-cpp-python with CUDA support using pre-built wheel (much faster!)
RUN pip install llama-cpp-python==0.3.16 --extra-index-url https://abetlen.github.io/llama-cpp-python/whl/cu124 --no-cache-dir

# Install remaining dependencies (llama-cpp-python is commented out in requirements.txt)
RUN pip install -r requirements.txt

# Use ARG to pass the secret token for secure use
#ARG HF_AUTH_TOKEN
# Download the Phi-3 model
#RUN hf login --token $HF_AUTH_TOKEN

# Stage 2: Final runtime image - CUDA Runtime is sufficient now
FROM nvidia/cuda:12.4.0-runtime-ubuntu22.04

WORKDIR /app

# Set timezone non-interactively
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC

# Install Python 3.11 and runtime libraries for llama-cpp-python
RUN apt-get update && apt-get install -y \
    software-properties-common \
    && add-apt-repository ppa:deadsnakes/ppa \
    && apt-get update && apt-get install -y \
    python3.11 \
    python3.11-venv \
    libgomp1 \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Copy the virtual environment with compiled llama-cpp-python from builder
COPY --from=builder /app/venv /app/venv
ENV PATH="/app/venv/bin:$PATH"

# Copy the downloaded model and files from the builder stage
COPY --from=builder /app/Phi-3-mini-4k-instruct-q4.gguf /app/

# Copy the rest of the application
COPY . /app

# Set build time environment variable
ARG BUILD_TIME
ENV BUILD_TIME=${BUILD_TIME}

# Set environment variables
ENV NAME=World

# Expose the port the app runs on
EXPOSE 5000

# Define the command to run the app
CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "5000"]