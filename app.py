from fastapi import FastAPI, HTTPException
from fastapi.staticfiles import StaticFiles
from fastapi.responses import HTMLResponse, StreamingResponse
from pydantic import BaseModel
from llama_cpp import Llama
import logging
import json
import asyncio
import os

app = FastAPI()
# Set up logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Initialize model immediately on startup
logger.info("Initializing Llama model with GPU support...")
logger.info(f"CUDA_VISIBLE_DEVICES: {os.environ.get('CUDA_VISIBLE_DEVICES', 'not set')}")
logger.info(f"NVIDIA_VISIBLE_DEVICES: {os.environ.get('NVIDIA_VISIBLE_DEVICES', 'not set')}")

# Try to detect CUDA availability
try:
    import llama_cpp
    logger.info(f"llama-cpp-python version: {llama_cpp.__version__}")
    logger.info(f"Model file exists: {os.path.exists('./Phi-3-mini-4k-instruct-q4.gguf')}")
    if os.path.exists('./Phi-3-mini-4k-instruct-q4.gguf'):
        size = os.path.getsize('./Phi-3-mini-4k-instruct-q4.gguf') / (1024**3)
        logger.info(f"Model file size: {size:.2f} GB")
except Exception as e:
    logger.warning(f"Failed to check CUDA: {e}")

# Load model with GPU support
logger.info("Loading model with GPU support (n_gpu_layers=-1 for all layers)...")
llm = Llama(
    model_path="./Phi-3-mini-4k-instruct-q4.gguf",
    n_ctx=4096,
    chat_format="llama-2",
    n_threads=1,  # Use 1 thread when GPU-accelerated to avoid CPU/GPU contention
    n_gpu_layers=-1,  # -1 = use all available GPU layers
    verbose=False,  # Disable verbose logging for better performance
    n_batch=512,  # Larger batch size for GPU
    use_mlock=True  # Lock model in memory for faster inference
)
logger.info("Model loaded successfully with GPU support!")

app.mount("/static", StaticFiles(directory="web"), name="static")

@app.get("/health")
async def health():
    """Health check endpoint"""
    return {"status": "healthy", "model_loaded": True}

@app.get("/buildinfo")
async def build_info():
    """Build information endpoint"""
    build_time = os.environ.get('BUILD_TIME', 'Unknown')
    return {
        "build_time": build_time,
        "model": "Phi-3-mini-4k-instruct-q4",
        "llama_cpp_version": llama_cpp.__version__
    }

@app.get("/", response_class=HTMLResponse)
async def read_index():
    with open("web/index.html") as f:
        return f.read()


class Item(BaseModel):
    prompt: str
    stream: bool = False


@app.post("/predict")
async def predict(item: Item):
    import time
    start_time = time.time()
    
    prompt = item.prompt
    if not prompt:
        logging.info("No prompt provided")
        return {"error": "No prompt provided"}

    # Format the prompt according to the model schema
    formatted_prompt = f"<|user|>\n{prompt}\n<|end|>\n<|assistant|>"

    logging.info(f"Received prompt (length: {len(prompt)} chars)")

    # Run the model
    output = llm(formatted_prompt, max_tokens=2048, stop=["<|end|>"], echo=False)
    logging.info(f"Generated {output.get('usage', {}).get('completion_tokens', 0)} tokens")

    # Extract usage and completion times
    usage = output.get("usage", {})
    prompt_tokens = usage.get("prompt_tokens", 0)
    completion_tokens = usage.get("completion_tokens", 0)
    total_tokens = usage.get("total_tokens", 0)

    # Add timings to the response
    elapsed_time = time.time() - start_time
    tokens_per_second = completion_tokens / elapsed_time if elapsed_time > 0 else 0
    
    logging.info(f"Generated {completion_tokens} tokens in {elapsed_time:.2f}s ({tokens_per_second:.2f} tokens/s)")
    
    response = {
        "response": output["choices"][0]["text"],
        "usage": {
            "prompt_tokens": prompt_tokens,
            "completion_tokens": completion_tokens,
            "total_tokens": total_tokens,
        },
        "performance": {
            "elapsed_seconds": round(elapsed_time, 2),
            "tokens_per_second": round(tokens_per_second, 2)
        }
    }
    return response

@app.post("/predictstream")
async def predictstream(item: Item):
    try:
     prompt = item.prompt
     if not prompt:
        logging.info("No prompt provided")
        return {"error": "No prompt provided"}

     logging.info(f"Received prompt: {prompt}")
     output = llm.create_chat_completion(
            messages=[
                { "role": "system", "content": "You are a helpful assistant." },
                { "role": "user", "content": f"{prompt}",}
            ], stream=True)
     
     # Define a generator to stream the model output
     async def token_generator():
        try:
            for chunk in output:
                delta = chunk['choices'][0]['delta']
                if 'content' in delta:
                    # Yield each token immediately with proper JSON formatting
                    yield json.dumps({"response": delta['content']})
                    # Small yield to allow the event loop to process
                    await asyncio.sleep(0)
        except Exception as e:
            logging.error(f"Error in token generator: {str(e)}")
            yield json.dumps({"error": str(e)})
        
     return StreamingResponse(token_generator(), media_type="text/event-stream")
    
    except asyncio.CancelledError:
        logging.info("Streaming cancelled")
        return {"error": "Streaming cancelled"}
    
    except Exception as e:
        logging.error(f"Error: {str(e)}")
        raise HTTPException(status_code=500, detail=str(e))
