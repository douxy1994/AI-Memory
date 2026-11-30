// AI Memory
// Copyright © 2026 douxy1994
// SPDX-License-Identifier: AGPL-3.0-only
//
using System.Diagnostics;
using AIMemory.Core.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;

namespace AIMemory.Windows.Services;

public enum HandoffDialogOutcome
{
    Closed,
    Copied,
    OpenedLocation,
}

public static class HandoffDialogHelper
{
    public static async Task<HandoffDialogOutcome> ShowAsync(
        XamlRoot xamlRoot,
        string title,
        HandoffRecord handoff,
        string filePath,
        string markdown)
    {
        var panel = new StackPanel { Spacing = 12, MinWidth = 520 };

        var guideBanner = new Border
        {
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(12, 10, 12, 10),
        };
        if (Application.Current.Resources.TryGetValue("HintBannerBrush", out var bannerBrush)
            && bannerBrush is Brush brush)
        {
            guideBanner.Background = brush;
        }
        guideBanner.Child = new TextBlock
        {
            Text = LocalizationService.Format("HandoffUsageGuide", handoff.ToAgent),
            TextWrapping = TextWrapping.Wrap,
        };
        panel.Children.Add(guideBanner);

        var locationPanel = new StackPanel { Spacing = 4 };
        locationPanel.Children.Add(new TextBlock
        {
            Text = LocalizationService.Get("HandoffFileLocation"),
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
        });
        locationPanel.Children.Add(new TextBlock
        {
            Text = filePath,
            TextWrapping = TextWrapping.Wrap,
            IsTextSelectionEnabled = true,
            FontFamily = new FontFamily("Cascadia Mono"),
            FontSize = 12,
            Opacity = 0.78,
        });
        panel.Children.Add(locationPanel);

        var previewPanel = new StackPanel { Spacing = 4 };
        previewPanel.Children.Add(new TextBlock
        {
            Text = LocalizationService.Get("HandoffPreviewLabel"),
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
        });
        previewPanel.Children.Add(new TextBox
        {
            Text = markdown,
            IsReadOnly = true,
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            MaxHeight = 280,
            FontFamily = new FontFamily("Cascadia Mono"),
            FontSize = 12,
        });
        panel.Children.Add(previewPanel);

        var dialog = new ContentDialog
        {
            XamlRoot = xamlRoot,
            Title = title,
            Content = new ScrollViewer
            {
                Content = panel,
                MaxHeight = 520,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            },
            PrimaryButtonText = LocalizationService.Get("CopyHandoff"),
            SecondaryButtonText = LocalizationService.Get("OpenHandoffLocation"),
            CloseButtonText = LocalizationService.Get("Done"),
            DefaultButton = ContentDialogButton.Primary,
        };

        var result = await dialog.ShowAsync();
        switch (result)
        {
            case ContentDialogResult.Primary:
                CopyText(markdown);
                return HandoffDialogOutcome.Copied;
            case ContentDialogResult.Secondary:
                RevealInExplorer(filePath);
                return HandoffDialogOutcome.OpenedLocation;
            default:
                return HandoffDialogOutcome.Closed;
        }
    }

    public static void CopyText(string value)
    {
        var package = new DataPackage();
        package.SetText(value);
        Clipboard.SetContent(package);
        Clipboard.Flush();
    }

    public static void RevealInExplorer(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath)) return;
        if (File.Exists(filePath))
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{filePath}\"")
            {
                UseShellExecute = true,
            });
            return;
        }
        var directory = Path.GetDirectoryName(filePath);
        if (!string.IsNullOrWhiteSpace(directory) && Directory.Exists(directory))
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"\"{directory}\"")
            {
                UseShellExecute = true,
            });
        }
    }
}
