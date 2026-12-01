package net.sitekings.blockthejunk

import net.sitekings.blockthejunk.core.JunkReport
import net.sitekings.blockthejunk.net.HttpRequest
import net.sitekings.blockthejunk.net.HttpResponse
import net.sitekings.blockthejunk.net.HttpTransport
import java.io.IOException

fun report(kind: String = "call", address: String = "+18435550100", body: String = "", source: String = "test") =
    JunkReport(kind = kind, address = address, body = body, source = source)

/** Records every request and answers from a script. Nothing here touches a network. */
class FakeTransport(private val answer: (HttpRequest) -> HttpResponse) : HttpTransport {
    val requests = mutableListOf<HttpRequest>()

    override fun execute(request: HttpRequest): HttpResponse {
        requests += request
        return answer(request)
    }

    companion object {
        fun offline() = FakeTransport { throw IOException("offline") }
        fun json(status: Int = 200, body: String) = FakeTransport { HttpResponse(status, body) }
    }
}
