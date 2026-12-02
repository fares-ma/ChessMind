using System.Text.Json.Serialization;
using ChessMind.Core.Data;
using ChessMind.Core.Services;

namespace ChessMind.Maui.Models;

[JsonSourceGenerationOptions(
    PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase,
    DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull)]
[JsonSerializable(typeof(List<string>))]
[JsonSerializable(typeof(List<SavedGame>))]
[JsonSerializable(typeof(List<PersonalMistakeCard>))]
[JsonSerializable(typeof(OnlinePlayerProfile))]
[JsonSerializable(typeof(List<ImportedOnlineGame>))]
[JsonSerializable(typeof(Dictionary<string, long>))]
[JsonSerializable(typeof(Dictionary<string, int>))]
[JsonSerializable(typeof(Dictionary<string, MasteryProgress>))]
[JsonSerializable(typeof(Dictionary<string, CustomMoveChoice>))]
[JsonSerializable(typeof(Dictionary<string, ThemeStatRecord>))]
[JsonSerializable(typeof(Dictionary<string, string>))]
[JsonSerializable(typeof(EcoOpeningLine))]
[JsonSerializable(typeof(List<EcoOpeningLine>))]
[JsonSerializable(typeof(ProgressBackupSnapshot))]
internal sealed partial class AppJsonContext : JsonSerializerContext
{
}
