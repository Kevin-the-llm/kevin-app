package io.github.kevin_the_llm.kevin

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.MessageCallback
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

/* Answers with the model on the phone (OfflineModel.kt), one question at a
 * time. The model takes about 3 GB of memory, so it is closed again when
 * nobody asked anything for a while. */
object OfflineKevin {
    /* Room for the question, the chat before it and the answer. */
    private const val MOST_TOKENS = 4096
    private const val MOST_ANSWER_TOKENS = 512
    private const val CLOSE_AFTER_MS = 5 * 60 * 1000L
    private const val TAG = "OfflineKevin"

    /* One answer on its way. The person can leave the chat at any moment, also
     * while the model still loads. */
    private class Answer {
        private var conversation: Conversation? = null
        private var isCancelled = false

        /* False when the answer was cancelled already. */
        @Synchronized
        fun start(newConversation: Conversation): Boolean {
            if (!isCancelled) conversation = newConversation
            return !isCancelled
        }

        @Synchronized
        fun end() {
            conversation = null
        }

        @Synchronized
        fun cancel() {
            isCancelled = true
            conversation?.cancelProcess()
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val closeWhenIdle = Runnable { close() }

    /* Only the worker thread uses it. */
    private var engine: Engine? = null

    /* Only the main thread uses it. */
    private var current: Answer? = null

    /* Answers [question]. [onPiece] gets the words as they come, and [onEnd]
     * tells if the answer is whole. Both run on the main thread. */
    fun answer(
        context: Context,
        instruction: String,
        history: List<Message>,
        question: String,
        onPiece: (String) -> Unit,
        onEnd: (Boolean) -> Unit,
    ) {
        main.removeCallbacks(closeWhenIdle)
        current?.cancel()
        val answer = Answer()
        current = answer
        val config = ConversationConfig(
            systemInstruction = Contents.of(instruction),
            initialMessages = history,
            maxOutputToken = MOST_ANSWER_TOKENS,
        )
        worker.execute {
            val isWhole = try {
                openEngine(context.applicationContext).createConversation(config).use { conversation ->
                    ask(answer, conversation, question) { piece ->
                        // Late words of an older answer don't belong to this one.
                        main.post { if (current === answer) onPiece(piece) }
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "The model could not answer", e)
                false
            }
            main.post {
                onEnd(isWhole)
                main.removeCallbacks(closeWhenIdle)
                main.postDelayed(closeWhenIdle, CLOSE_AFTER_MS)
            }
        }
    }

    fun cancel() {
        current?.cancel()
    }

    /* Gives the memory back. The next question loads the model again. */
    fun close() {
        cancel()
        worker.execute {
            engine?.close()
            engine = null
        }
    }

    private fun openEngine(context: Context): Engine {
        engine?.let { return it }
        val modelFile = OfflineModel.readyFile(context) ?: throw IllegalStateException("No model")
        val cacheFolder = OfflineModel.cacheFolder(context)
        cacheFolder.mkdirs()
        // Not the graphics chip: on some phones it garbles numbers.
        val config = EngineConfig(
            modelPath = modelFile.path,
            backend = Backend.CPU(),
            maxNumTokens = MOST_TOKENS,
            cacheDir = cacheFolder.path,
        )
        val newEngine = Engine(config)
        newEngine.initialize()
        engine = newEngine
        return newEngine
    }

    /* Waits for the whole answer. False when it broke off. */
    private fun ask(
        answer: Answer,
        conversation: Conversation,
        question: String,
        onPiece: (String) -> Unit,
    ): Boolean {
        if (!answer.start(conversation)) return false
        val ended = CountDownLatch(1)
        var isWhole = false
        conversation.sendMessageStream(question, object : MessageCallback {
            override fun onMessage(message: Message) = onPiece(message.toString())

            override fun onDone() {
                isWhole = true
                ended.countDown()
            }

            override fun onError(throwable: Throwable) {
                Log.w(TAG, "The answer broke off", throwable)
                ended.countDown()
            }
        })
        ended.await()
        answer.end()
        return isWhole
    }
}
