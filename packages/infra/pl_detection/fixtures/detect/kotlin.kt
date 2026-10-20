data class User(val id: Int, val name: String)

fun main() {
    val users = listOf(User(1, "a"), User(2, "b"))
    val byId = users.associateBy { it.id }
    println(byId[2]?.name ?: "none")
}
