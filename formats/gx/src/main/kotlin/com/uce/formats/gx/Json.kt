package com.uce.formats.gx

/**
 * Minimal JSON model for channel files: keeps object key order and number tokens exactly as written,
 * so a value that was not edited serialises back to the same text. No external dependency, no
 * reflection — the input is untrusted device data and is only ever treated as data.
 */
sealed interface JValue

data class JObject(val fields: LinkedHashMap<String, JValue>) : JValue {
    operator fun get(key: String): JValue? = fields[key]
    fun string(key: String): String? = (fields[key] as? JString)?.value
    fun int(key: String): Int? = (fields[key] as? JNumber)?.raw?.toIntOrNull()
    fun array(key: String): List<JValue>? = (fields[key] as? JArray)?.items

    /** Copy with [key] replaced (or appended when missing), keeping the original key order. */
    fun with(key: String, value: JValue): JObject = JObject(LinkedHashMap(fields).also { it[key] = value })
}

data class JArray(val items: List<JValue>) : JValue
data class JString(val value: String) : JValue

/** Number kept as its source token, e.g. "27500" or "-1". */
data class JNumber(val raw: String) : JValue {
    constructor(value: Int) : this(value.toString())
}

data class JBool(val value: Boolean) : JValue
data object JNull : JValue

class JsonException(message: String, val offset: Int) : RuntimeException("$message at offset $offset")

/** A top-level object together with its exact source text. */
data class RawObject(val value: JObject, val raw: String, val offset: Int)

object Json {
    private const val MAX_DEPTH = 32

    /**
     * Parses a sequence of top-level JSON objects written back to back (optionally separated by
     * whitespace), as used by GX ".chl" channel files.
     */
    fun parseConcatenated(text: String, maxObjects: Int = 200_000): List<RawObject> {
        val p = Parser(text)
        val out = ArrayList<RawObject>()
        while (true) {
            p.skipWhitespace()
            if (p.pos >= text.length) break
            if (out.size >= maxObjects) throw JsonException("Too many objects", p.pos)
            val start = p.pos
            val v = p.value(0) as? JObject ?: throw JsonException("Expected an object", start)
            out += RawObject(v, text.substring(start, p.pos), start)
        }
        return out
    }

    fun parse(text: String): JValue {
        val p = Parser(text)
        p.skipWhitespace()
        val v = p.value(0)
        p.skipWhitespace()
        if (p.pos != text.length) throw JsonException("Trailing data", p.pos)
        return v
    }

    /** Compact serialisation (no spaces), non-ASCII written as-is, matching the device files. */
    fun write(value: JValue): String = StringBuilder().also { write(value, it) }.toString()

    fun write(value: JValue, out: StringBuilder) {
        when (value) {
            is JObject -> {
                out.append('{')
                var first = true
                for ((k, v) in value.fields) {
                    if (!first) out.append(',')
                    first = false
                    writeString(k, out)
                    out.append(':')
                    write(v, out)
                }
                out.append('}')
            }
            is JArray -> {
                out.append('[')
                value.items.forEachIndexed { i, v ->
                    if (i > 0) out.append(',')
                    write(v, out)
                }
                out.append(']')
            }
            is JString -> writeString(value.value, out)
            is JNumber -> out.append(value.raw)
            is JBool -> out.append(if (value.value) "true" else "false")
            JNull -> out.append("null")
        }
    }

    fun writeString(s: String, out: StringBuilder) {
        out.append('"')
        for (c in s) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                else -> if (c < ' ') out.append("\\u").append(c.code.toString(16).padStart(4, '0')) else out.append(c)
            }
        }
        out.append('"')
    }

    private class Parser(val s: String) {
        var pos = 0

        fun skipWhitespace() {
            while (pos < s.length && (s[pos] == ' ' || s[pos] == '\n' || s[pos] == '\r' || s[pos] == '\t')) pos++
        }

        fun value(depth: Int): JValue {
            if (depth > MAX_DEPTH) throw JsonException("Nesting too deep", pos)
            skipWhitespace()
            if (pos >= s.length) throw JsonException("Unexpected end of data", pos)
            return when (val c = s[pos]) {
                '{' -> obj(depth)
                '[' -> arr(depth)
                '"' -> JString(str())
                't' -> literal("true", JBool(true))
                'f' -> literal("false", JBool(false))
                'n' -> literal("null", JNull)
                else -> if (c == '-' || c in '0'..'9') num() else throw JsonException("Unexpected character '${c}'", pos)
            }
        }

        private fun literal(word: String, v: JValue): JValue {
            if (!s.startsWith(word, pos)) throw JsonException("Invalid literal", pos)
            pos += word.length
            return v
        }

        private fun obj(depth: Int): JObject {
            pos++ // {
            val map = LinkedHashMap<String, JValue>()
            skipWhitespace()
            if (peek() == '}') { pos++; return JObject(map) }
            while (true) {
                skipWhitespace()
                if (peek() != '"') throw JsonException("Expected a key", pos)
                val key = str()
                skipWhitespace()
                if (peek() != ':') throw JsonException("Expected ':'", pos)
                pos++
                if (map.containsKey(key)) throw JsonException("Duplicate key '$key'", pos)
                map[key] = value(depth + 1)
                skipWhitespace()
                when (peek()) {
                    ',' -> pos++
                    '}' -> { pos++; return JObject(map) }
                    else -> throw JsonException("Expected ',' or '}'", pos)
                }
            }
        }

        private fun arr(depth: Int): JArray {
            pos++ // [
            val items = ArrayList<JValue>()
            skipWhitespace()
            if (peek() == ']') { pos++; return JArray(items) }
            while (true) {
                items += value(depth + 1)
                skipWhitespace()
                when (peek()) {
                    ',' -> pos++
                    ']' -> { pos++; return JArray(items) }
                    else -> throw JsonException("Expected ',' or ']'", pos)
                }
            }
        }

        private fun num(): JNumber {
            val start = pos
            if (peek() == '-') pos++
            while (pos < s.length && (s[pos].isDigit() || s[pos] in ".eE+-")) pos++
            val raw = s.substring(start, pos)
            if (raw == "-" || raw.toDoubleOrNull() == null) throw JsonException("Invalid number '$raw'", start)
            return JNumber(raw)
        }

        private fun str(): String {
            pos++ // opening quote
            val sb = StringBuilder()
            while (true) {
                if (pos >= s.length) throw JsonException("Unterminated string", pos)
                val c = s[pos++]
                when {
                    c == '"' -> return sb.toString()
                    c == '\\' -> {
                        if (pos >= s.length) throw JsonException("Unterminated escape", pos)
                        when (val e = s[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > s.length) throw JsonException("Bad unicode escape", pos)
                                val code = s.substring(pos, pos + 4).toIntOrNull(16) ?: throw JsonException("Bad unicode escape", pos)
                                sb.append(code.toChar()); pos += 4
                            }
                            else -> throw JsonException("Bad escape '\\$e'", pos)
                        }
                    }
                    else -> sb.append(c)
                }
            }
        }

        private fun peek(): Char = if (pos < s.length) s[pos] else '\u0000'
    }
}
