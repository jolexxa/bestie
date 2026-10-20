using System;
using System.Collections.Generic;

namespace Chickensoft.Demo;

public sealed class Inventory {
  private readonly List<string> _items = new();
  public void Add(string item) => _items.Add(item);
  public int Count => _items.Count;
}
