const converter = new showdown.Converter()

async function runstream(){
    let prompt = document.querySelector("#question").value

    /*const response = await fetch("http://localhost:11434/api/generate", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            model: "deepseek-r1:7b",
            prompt: prompt,
            stream: true
        })
    })*/

    const response = await fetch("/predictstream", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*",
        },
        body: JSON.stringify({
            prompt: prompt,
            stream: true
        })
    })

    const reader = response.body.getReader()
    const decoder = new TextDecoder()

    let entireResponse = ""
    while (true) {
        const { done, value } = await reader.read();
        if (done) break
        const chunk = decoder.decode(value, { stream: true })
        
        // Handle multiple JSON objects in a single chunk
        const jsonObjects = chunk.match(/\{[^}]+\}/g);
        if (jsonObjects) {
            for (const jsonStr of jsonObjects) {
                try {
                    const chunkJson = JSON.parse(jsonStr);
                    if (chunkJson.response) {
                        entireResponse += chunkJson.response;
                    }
                } catch (e) {
                    console.error("Failed to parse JSON:", jsonStr, e);
                }
            }
        }

        entireResponse = entireResponse.replace("<think>", `<div id="think">`)
        entireResponse = entireResponse.replace("</think>", `</div>`)
        let entireResponseAsHtml = converter.makeHtml(entireResponse)
        document.querySelector("#answer").innerHTML = entireResponseAsHtml
    }
    
    document.querySelector("#question").value = ""
}

async function run(){
    let prompt = document.querySelector("#question").value

    const response = await fetch("/predict", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*",
        },
        body: JSON.stringify({
            prompt: prompt,
            stream: true
        })
    })

    const reader = response.body.getReader()
    const decoder = new TextDecoder()

    let entireResponse = ""
    while (true) {
        const { done, value } = await reader.read();
        if (done) break
        const chunk = decoder.decode(value, { stream: true })
        
        // Handle multiple JSON objects in a single chunk
        const jsonObjects = chunk.match(/\{[^}]+\}/g);
        if (jsonObjects) {
            for (const jsonStr of jsonObjects) {
                try {
                    const chunkJson = JSON.parse(jsonStr);
                    if (chunkJson.response) {
                        entireResponse += chunkJson.response;
                    }
                } catch (e) {
                    console.error("Failed to parse JSON:", jsonStr, e);
                }
            }
        }

        entireResponse = entireResponse.replace("<think>", `<div id="think">`)
        entireResponse = entireResponse.replace("</think>", `</div>`)
        let entireResponseAsHtml = converter.makeHtml(entireResponse)
        document.querySelector("#answer").innerHTML = entireResponseAsHtml
    }
    
    document.querySelector("#question").value = ""
}