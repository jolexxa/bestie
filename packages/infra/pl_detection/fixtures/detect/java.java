import java.util.List;
import java.util.ArrayList;

public class Inventory {
    private final List<String> items = new ArrayList<>();

    public void add(String item) {
        items.add(item);
    }

    public static void main(String[] args) {
        System.out.println(new Inventory().items.size());
    }
}
