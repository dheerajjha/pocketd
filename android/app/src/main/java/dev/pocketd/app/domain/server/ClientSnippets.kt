package dev.pocketd.app.domain.server

import kotlinx.serialization.Serializable

/** Settings for one client, ready to paste on the laptop, where pasting is free. */
@Serializable
data class ClientSnippet(val id: String, val title: String, val language: String, val body: String, val note: String? = null)

object ClientSnippets {
    /** The OpenAI dialect lives under `/v1` and Ollama's at the root. Mixing them up is the usual reason a client can't connect. */
    fun all(baseUrl: String, apiKey: String?, model: String): List<ClientSnippet> {
        val v1 = "$baseUrl/v1"
        val curlAuth = apiKey?.let { "\n  -H \"Authorization: Bearer $it\" \\" }.orEmpty()
        val httpAuth = apiKey?.let { ", \"Authorization\": \"Bearer $it\"" }.orEmpty()
        return listOf(
            ClientSnippet(
                "curl", "curl", "bash",
                "curl $v1/chat/completions \\\n  -H \"Content-Type: application/json\" \\$curlAuth\n" +
                    "  -d '{\"model\":\"$model\",\"messages\":[{\"role\":\"user\",\"content\":\"hello\"}]}'",
            ),
            ClientSnippet(
                "python", "Python", "python",
                listOf(
                    "import json", "from urllib.request import Request, urlopen", "",
                    "request = Request(", "    \"$v1/chat/completions\",", "    data=json.dumps({", "        \"model\": \"$model\",",
                    "        \"messages\": [{\"role\": \"user\", \"content\": \"hello\"}],", "        \"stream\": False,", "        \"max_tokens\": 64,",
                    "    }).encode(),", "    headers={\"Content-Type\": \"application/json\"$httpAuth},", ")",
                    "with urlopen(request, timeout=120) as response:", "    result = json.load(response)",
                    "print(result[\"choices\"][0][\"message\"][\"content\"])",
                ).joinToString("\n"),
                "Uses Python's standard library; no package to install.",
            ),
            ClientSnippet(
                "javascript", "JavaScript", "javascript",
                listOf(
                    "const response = await fetch(\"$v1/chat/completions\", {", "  method: \"POST\",",
                    "  headers: {\"Content-Type\": \"application/json\"$httpAuth},", "  body: JSON.stringify({", "    model: \"$model\",",
                    "    messages: [{role: \"user\", content: \"hello\"}],", "    stream: false,", "    max_tokens: 64,", "  }),", "});",
                    "const result = await response.json();", "if (!response.ok) {", "  throw new Error(result.error?.message ?? \"Request failed\");", "}",
                    "console.log(result.choices[0].message.content);",
                ).joinToString("\n"),
                "Uses built-in fetch; no SDK to install.",
            ),
            ClientSnippet(
                "open-webui", "Open WebUI", "text",
                "Settings → Connections → Ollama\n\n  URL:     $baseUrl\n  API key: ${apiKey ?: "(leave blank)"}",
                "Open WebUI in Docker cannot reach your phone on the host network. Run it with --network host, or add --add-host and use your phone's address.",
            ),
        )
    }
}
