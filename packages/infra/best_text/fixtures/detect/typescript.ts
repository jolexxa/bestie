interface User {
  id: number;
  name: string;
}

export const byId = (users: User[], id: number): User | undefined =>
  users.find((user) => user.id === id);
